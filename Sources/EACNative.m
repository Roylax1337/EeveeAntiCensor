#import "EACNative.h"
#import "EACQueue.h"
#import "EACSync.h"
#import "EACCatalog.h"
#import "EACSources.h"
#import "EACUsage.h"
#import "EACCatalogFeed.h"
#import "EACStorage.h"
#import "EACOffline.h"
#import "EACDecoder.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import <stdatomic.h>
#import <math.h>
#import <time.h>

@interface EACDecodedTrack : NSObject
@property(nonatomic, strong) NSData *pcm;
@property(nonatomic, strong) NSData *marks;
@end
@implementation EACDecodedTrack
@end

// The audio callback never waits or touches Objective-C objects. Only the
// serial worker installs or releases PCM. It can wait for an in-flight render.
static atomic_flag busy = ATOMIC_FLAG_INIT;
static atomic_bool ready, spotifyOnly;
static NSString *const modeKey = @"EACSpotifyOnly";
static NSString *const exclusionsKey = @"EACExcludedTrackIDs";
// Owned by the serial player queue. Never consulted from the render callback.
static NSMutableSet<NSString *> *excludedIDs;
static NSString *const namesKey = @"EACExcludedTrackNames";
static NSMutableDictionary<NSString *, NSDictionary *> *excludedNames;
static BOOL currentAvailable;
static atomic_uint generation;
static atomic_uint queueRevision;
static atomic_uint outputRevision, installedOutput;
static atomic_bool interrupted;
static unsigned activeOutput;
static unsigned upcomingRevision, previewRevision;
static unsigned installed;
static EACDecodedTrack *owner;
static NSData *preview;
static EACSync cursor;
static NSString *current;
static NSURL *currentLink, *queuedLinks[EACQueueDepth];
static NSArray<NSDictionary *> *queued, *priorQueue, *visibleQueue;
static NSCache<NSString *, NSURL *> *rowSources;
static BOOL cacheOnlyNext;
// Low bit reports the result of the most recent audio callback. A stale
// callback must never keep the indicator green when rendering stops.
static atomic_uint_fast64_t renderStamp;

// Serial worker only. Device volume is applied downstream by iOS and
// must never be sampled or restored as part of the track's mix.
static NSArray *playbackOutput(void) {
    NSArray<AVAudioSessionPortDescription *> *outputs = AVAudioSession.sharedInstance.currentRoute.outputs;
    if (outputs.count != 1) return nil;
    AVAudioSessionPortDescription *port = outputs.firstObject;
    if (!port.UID.length || !port.portType.length) return nil;
    return @[port.portType, port.UID];
}

bool EACReady(void) {
    return atomic_load(&ready) && !atomic_load(&spotifyOnly) && !atomic_load(&interrupted) &&
           atomic_load(&installedOutput) == atomic_load(&outputRevision);
}

bool EACRender(float **lanes, unsigned channels, unsigned frames, double rate) {
    if (!EACReady() || channels != 2 || atomic_flag_test_and_set(&busy)) return false;
    if (cursor.revision != atomic_load(&queueRevision)) cursor.next = NULL;
    bool ok = installed == atomic_load(&generation) && rate == cursor.rate &&
              EACReplace(&cursor, lanes[0], lanes[1], frames);
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    atomic_store_explicit(&renderStamp, (now & ~UINT64_C(1)) | ok, memory_order_relaxed);
    atomic_flag_clear(&busy);
    return ok;
}

static void install(EACDecodedTrack *track, unsigned rate, double seconds, unsigned tag, bool warm, bool transients) {
    if (tag != atomic_load(&generation)) return;
    // Keep at most one in-memory bookmark. A pause can produce multiple
    // empty player states or a category-change notification with the same
    // physical output. Compare the route when installing actual PCM.
    static NSString *levelID;
    static NSURL *levelSource;
    static NSArray *levelOutput;
    static unsigned levelRate, levelRevision;
    BOOL same = !atomic_load(&spotifyOnly) && (!current ||
                ([levelID isEqual:current] && ![excludedIDs containsObject:current]));
    if (track) {
        NSArray *output = playbackOutput();
        BOOL sameOutput = output && levelOutput ? [output isEqual:levelOutput] :
                          activeOutput == levelRevision;
        same = same && current && [levelSource isEqual:currentLink] && rate == levelRate && sameOutput;
        levelID = current;
        levelSource = currentLink;
        levelRate = rate;
        levelOutput = output;
        levelRevision = activeOutput;
    }
    atomic_store(&ready, false);
    while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
    EACResume resume = same ? EACSaveResume(&cursor) : (EACResume){0};
    owner = track;
    atomic_store(&renderStamp, 0);
    preview = nil;
    cursor = (EACSync){.pcm = owner.pcm.bytes, .length = owner.pcm.length / 4,
                       .marks = owner.marks.bytes,
                       .cursor = llround(seconds * rate), .rate = rate, .warmStart = warm,
                       .transients = transients, .resume = resume};
    installed = tag;
    atomic_store(&installedOutput, activeOutput);
    atomic_flag_clear(&busy);
    atomic_store(&ready, track != nil && !atomic_load(&spotifyOnly) && tag == atomic_load(&generation));
    EACOfflinePlaybackChanged(track != nil);
}

static void stagePreview(NSData *pcm, unsigned rate, unsigned tag, unsigned revision) {
    // Keep at most 250 ms alive independently of NSCache eviction.
    NSUInteger start = 4 * EACLeadingSilence(pcm.bytes, pcm.length / 4, rate);
    unsigned quiet = EACQuietIntro(pcm.bytes, pcm.length / 4, rate);
    NSData *prefix = [pcm subdataWithRange:NSMakeRange(start, MIN(pcm.length - start, rate))];
    while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
    if (tag == installed && tag == atomic_load(&generation) && rate == cursor.rate &&
        revision == atomic_load(&queueRevision) && cursor.cursor < cursor.length) {
        preview = prefix;
        previewRevision = revision;
        cursor.next = preview.bytes;
        cursor.nextFrames = (unsigned)(preview.length / 4);
        cursor.nextTrim = quiet > start / 4 ? quiet - (unsigned)(start / 4) : 0;
        cursor.revision = revision;
    }
    atomic_flag_clear(&busy);
}

static dispatch_queue_t work;
static double anchor, stamp;
static BOOL playing;
static EACPhase playerPhase = EACWaiting;
static BOOL catalogFailed;
static unsigned sampleRate, activeTag;
static EACCatalog *catalog;
static NSDictionary *currentInfo;
// Mutable only on work. A download may become current while it is prefetching.
@interface EACTransfer : NSObject <EACDownloadHandle> {
@public
    EACMeter meter;
}
@property(nonatomic, strong) NSURLSessionDownloadTask *task;
@property(nonatomic, copy) NSArray<NSURL *> *untried;
@property(nonatomic) NSUInteger attempt;
@property(nonatomic, copy) NSString *problem;
@property(nonatomic) BOOL audio, repaired;
@property(nonatomic) NSUInteger retirement;
@property(nonatomic) unsigned failures;
@property(nonatomic) NSUInteger retryID;
@property(nonatomic) double retryAt;
@end
@implementation EACTransfer
- (void)cancel {
    ++self.attempt;
    [self.task cancel];
    self.task = nil;
    self.untried = nil;
}
@end
@implementation EACTransferInfo
@end

static NSMutableDictionary<NSURL *, EACTransfer *> *transfers;
static NSString *const diskKey = @"EACCacheLimitMB";
static const uint64_t megabyte = 1024 * 1024;
static uint64_t diskLimit;
static NSURL *folder;
static NSCache<NSString *, EACDecodedTrack *> *decoded;
static NSURLSession *session;
// Immutable routes and short-lived per-directory outages belong to work.
// transfers, the cache and the synchronizer always see canonical URLs.
static NSDictionary *audioPlan;
static NSMutableDictionary<NSURL *, NSNumber *> *deferredAudio;
static void prepare(NSURL *url);
static void prefetch(void);

static NSURL *lookup(NSString *key, NSDictionary *info) {
    if (!key) return nil;
    return [catalog lookup:key title:info[@"title"] artists:info[@"artists"] durationMS:[info[@"durationMS"] doubleValue]];
}

static void displayResult(NSString *sid, NSDictionary *info, NSURL *source) {
    EACCatalog *index = catalog;
    if (!index) return;
    dispatch_async(dispatch_get_main_queue(), ^{ EACDisplayResult(index, sid, info, source); });
}

// A title may arrive after the ID, including for exclusions from beta 1.
static void rememberExcluded(NSString *key, NSDictionary *info) {
    if (!key || ![excludedIDs containsObject:key] || !info[@"title"]) return;
    NSArray *artists = [NSOrderedSet orderedSetWithArray:info[@"artists"] ?: @[]].array;
    NSDictionary *name = @{@"title":info[@"title"], @"artist":[artists componentsJoinedByString:@", "]};
    if ([excludedNames[key] isEqual:name]) return;
    excludedNames[key] = name;
    [NSUserDefaults.standardUserDefaults setObject:excludedNames forKey:namesKey];
}

static BOOL selected(NSURL *url) {
    if ([url isEqual:currentLink]) return YES;
    for (unsigned i = 0; i < EACQueueDepth; ++i)
        if ([url isEqual:queuedLinks[i]]) return YES;
    return NO;
}

static void updateLinks(BOOL queueChanged) {
    NSURL *now = lookup(current, currentInfo);
    // Availability is independent of permission to use this source.
    currentAvailable = now != nil;
    if (current && (now || currentInfo)) {
        // Repeated plays can arrive in an ID-only queue while the UI is asleep.
        if (now) [rowSources setObject:now forKey:current];
        else [rowSources removeObjectForKey:current];
        displayResult(current, currentInfo, now);
    }
    if (current && [excludedIDs containsObject:current]) now = nil;
    if (currentLink && ![currentLink isEqual:now]) install(nil, 0, 0, activeTag, false, false);
    currentLink = now;
    EACOfflineTrack(current, now);
    rememberExcluded(current, currentInfo);

    NSURL *oldNext = queuedLinks[0];
    BOOL wasCacheOnly = cacheOnlyNext;
    cacheOnlyNext = NO;
    NSMutableSet *reserved = [NSMutableSet set];
    if (now.lastPathComponent) [reserved addObject:now.lastPathComponent];
    NSURL *backgroundTask = nil;
    for (unsigned i = 0; i < EACQueueDepth; ++i) {
        NSDictionary *entry = i < queued.count ? queued[i] : nil;
        NSString *key = entry[@"id"];
        NSDictionary *info = entry[@"info"];
        queuedLinks[i] = nil;
        if ([key isEqual:current]) continue;
        NSURL *link = lookup(key, info);
        if (link) displayResult(key, info, link);
        rememberExcluded(key, info);
        BOOL hint = !link;
        if (hint) {
            NSDictionary *row = i < visibleQueue.count ? visibleQueue[i] : nil;
            if (!key && info && !excludedIDs.count) link = [catalog prefetchForInfo:info];
            if (!link) link = EACQueueHint(entry, row, rowSources, excludedIDs);
            key = key ?: row[@"id"];
            if ([key isEqual:current]) continue;
        }
        if (!EACReserveQueuedFile(key, link, excludedIDs, reserved)) continue;
        queuedLinks[i] = link;
        if (!i) cacheOnlyNext = hint;
        // A skip can demote a playing download into a queue that already has
        // a prefetch. Keep only the nearest one to leave room for playback.
        if (!backgroundTask && transfers[link].task) backgroundTask = link;
    }
    if (oldNext && (wasCacheOnly != cacheOnlyNext || ![oldNext isEqual:queuedLinks[0]])) {
        while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
        cursor.next = NULL;
        preview = nil;
        atomic_flag_clear(&busy);
    }

    for (NSURL *url in transfers.allKeys) {
        EACTransfer *transfer = transfers[url];
        if (selected(url)) {
            transfer.retirement = 0;
            if (transfer.task && ![url isEqual:now] && ![url isEqual:backgroundTask]) {
                [transfer cancel];
                [transfers removeObjectForKey:url];
                continue;
            }
            transfer.task.priority = [url isEqual:now] ? NSURLSessionTaskPriorityHigh : NSURLSessionTaskPriorityLow;
            continue;
        }
        // Spotify can remove the incoming song from the queue just before
        // announcing it as current. Let that event promote the same request.
        if (transfer.task && !backgroundTask && (transfer.retirement || queueChanged)) {
            if (transfer.retirement) continue;
            static NSUInteger serial;
            NSUInteger token = ++serial;
            transfer.retirement = token;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), work, ^{
                if (transfers[url] != transfer || transfer.retirement != token) return;
                [transfer cancel];
                [transfers removeObjectForKey:url];
                prefetch();
            });
            continue;
        }
        [transfer cancel];
        [transfers removeObjectForKey:url];
    }
}

static dispatch_queue_t indexing;
// Keep only catalog-issued URLs and value snapshots from the UI. A normal
// playlist row can enrich an ID already in the player queue, never enqueue one.
void EACRememberSource(EACCatalog *index, NSString *key, NSURL *url) {
    if (!work || !url || key.length != 22) return;
    dispatch_async(work, ^{
        if (catalog != index || [[rowSources objectForKey:key] isEqual:url]) return;
        [rowSources setObject:url forKey:key];
        for (NSDictionary *entry in queued) {
            if (![entry[@"id"] isEqual:key]) continue;
            updateLinks(NO);
            prefetch();
            break;
        }
    });
}

void EACVisibleQueue(EACCatalog *index, NSString *ownerID, NSArray<NSDictionary *> *rows) {
    if (!work || !ownerID || rows.count > EACQueueDepth + 1) return;
    dispatch_async(work, ^{
        if (catalog != index || ![current isEqual:ownerID] || activeTag != atomic_load(&generation)) return;
        NSArray *next = EACNextVisibleRows(rows, current, currentInfo[@"title"]);
        if ([visibleQueue isEqual:next]) return;
        visibleQueue = next;
        updateLinks(YES);
        prefetch();
    });
}

typedef void (^EACAudioResult)(NSURL *, NSString *, EACRecovery);

static void attemptAudio(EACTransfer *transfer, NSArray<NSURL *> *targets, NSUInteger index,
                         float priority, BOOL wifiOnly, EACRecovery prior, EACAudioResult done) {
    NSURL *url = targets[index];
    BOOL more = index + 1 < targets.count;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    // Bound a stalled primary while keeping the usual resource limit for
    // slow connections that are still making progress.
    if (more) request.timeoutInterval = 6;
    if (wifiOnly) {
        request.allowsCellularAccess = NO;
        request.allowsExpensiveNetworkAccess = NO;
    }
    NSUInteger token = ++transfer.attempt;
    transfer->meter = (EACMeter){.stamp = NSProcessInfo.processInfo.systemUptime, .speed = -1};
    transfer.task = [session downloadTaskWithRequest:request completionHandler:
        ^(NSURL *tmp, NSURLResponse *response, NSError *error) {
        NSNumber *size = nil;
        [tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ?
                                  (NSHTTPURLResponse *)response : nil;
        EACRecovery recovery;
        NSString *problem = EACDownloadProblem(url, http, error, size.unsignedLongLongValue, 20 * megabyte, &recovery);
        // An unavailable host can return an HTML error page with HTTP 200.
        if (!problem && (targets.count > 1 || !EACValidAudioLink(url.lastPathComponent, url.absoluteString)) &&
            !EACOfflineAudioFile(tmp)) {
            problem = @"Источник вернул файл без аудио";
            recovery = EACManualRetry;
        }
        // The temporary URL is valid only inside the session completion handler.
        dispatch_sync(work, ^{
            if (token != transfer.attempt || !transfer.task) return;
            float livePriority = transfer.task.priority;
            transfer.task = nil;
            NSURL *root = url.URLByDeletingLastPathComponent;
            EACRecovery result = recovery;
            if (problem) {
                EACMirrorAction action = EACMirrorFailure(http.statusCode, error);
                // A 404 on the last replica must not suppress a bounded
                // retry after a transient outage on another one.
                if (action != EACStopMirrors) result = MAX(prior, recovery);
                if (action == EACDeferMirror && targets.count > 1) {
                    if (deferredAudio.count >= 128) [deferredAudio removeAllObjects];
                    deferredAudio[root] = @(NSProcessInfo.processInfo.systemUptime + 60);
                }
                if (more && action != EACStopMirrors && !atomic_load(&spotifyOnly)) {
                    attemptAudio(transfer, targets, index + 1, livePriority, wifiOnly, result, done);
                    return;
                }
            } else {
                [deferredAudio removeObjectForKey:root];
                if (more) transfer.untried = [targets subarrayWithRange:NSMakeRange(index + 1, targets.count - index - 1)];
            }
            done(problem ? nil : tmp, problem, result);
        });
    }];
    transfer.task.priority = priority;
    [transfer.task resume];
}

static void requestAudio(EACTransfer *transfer, NSURL *url, float priority, BOOL wifiOnly, EACAudioResult done) {
    NSArray *targets = transfer.repaired ? transfer.untried : nil;
    transfer.untried = nil;
    if (!targets.count) targets = EACMirrorOrder(EACAudioCandidates(audioPlan, url), deferredAudio,
                                                  NSProcessInfo.processInfo.systemUptime);
    if (!targets.count) {
        NSUInteger token = ++transfer.attempt;
        dispatch_async(work, ^{
            if (token == transfer.attempt) done(nil, @"Некорректный адрес источника", EACNoRetry);
        });
        return;
    }
    attemptAudio(transfer, targets, 0, priority, wifiOnly, EACNoRetry, done);
}

BOOL EACPlayerDownloading(void) {
    for (EACTransfer *transfer in transfers.allValues)
        if (transfer.task) return YES;
    return NO;
}

id<EACDownloadHandle> EACOfflineFetch(NSURL *url, BOOL wifiOnly, EACAudioResult done) {
    EACTransfer *transfer = [EACTransfer new];
    requestAudio(transfer, url, NSURLSessionTaskPriorityLow, wifiOnly, done);
    return transfer;
}

static void prepareSelected(NSURL *url) {
    if (playing && [currentLink isEqual:url]) prepare(currentLink);
    prefetch();
}

static NSSet *protectedFiles(void) {
    NSMutableSet *keep = [NSMutableSet set];
    for (unsigned i = 0; i <= EACQueueDepth; ++i) {
        NSURL *url = i ? queuedLinks[i - 1] : currentLink;
        if (!EACValidTrackKey(url.lastPathComponent)) continue;
        [keep addObject:EACAudioPath(folder, url.lastPathComponent, NO).lastPathComponent];
        [keep addObject:EACAudioPath(folder, url.lastPathComponent, YES).lastPathComponent];
    }
    return keep;
}

static NSString *cacheAudio(NSURL *tmp, NSString *name) {
    NSNumber *size = nil;
    if (![tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size)
        return @"Не удалось прочитать загруженный файл";
    if (!EACMakeRoom(folder, protectedFiles(), diskLimit, size.unsignedLongLongValue))
        return @"Не удалось освободить место в кеше";
    NSURL *local = EACAudioPath(folder, name, EACIsMP4(tmp));
    NSError *error = nil;
    if ([NSFileManager.defaultManager moveItemAtURL:tmp toURL:local error:&error]) return nil;
    return error.code == NSFileWriteOutOfSpaceError ? @"Недостаточно места на устройстве" :
           [NSString stringWithFormat:@"Ошибка сохранения в кеш (%ld)", (long)error.code];
}

// Every failure gets a distinct token. An open menu and a scheduled retry
// can race, but only one of them can consume it for the selected source.
static void failed(NSURL *url, EACTransfer *transfer, NSString *reason, EACRecovery recovery) {
    static NSUInteger serial;
    transfer.problem = reason;
    transfer.retryID = recovery == EACNoRetry ? 0 : ++serial;
    unsigned delay = recovery == EACAutoRetry ? EACRetryDelay(++transfer.failures) : 0;
    if (!delay) return;
    NSUInteger token = transfer.retryID;
    transfer.retryAt = NSProcessInfo.processInfo.systemUptime + delay;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay * NSEC_PER_SEC), work, ^{
        if (transfers[url] != transfer || transfer.retryID != token) return;
        transfer.problem = nil;
        transfer.retryID = 0;
        transfer.retryAt = 0;
        prepareSelected(url);
    });
}

static BOOL discardAudio(NSURL *url, EACTransfer *transfer) {
    [decoded removeObjectForKey:[url.lastPathComponent stringByAppendingString:@"-44100"]];
    [decoded removeObjectForKey:[url.lastPathComponent stringByAppendingString:@"-48000"]];
    NSURL *file = EACLocalAudio(folder, EACSavedDirectory(), url.lastPathComponent);
    if (!file) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:file.path error:nil];
    if ([attrs[NSFileType] isEqual:NSFileTypeRegular] && [fm removeItemAtURL:file error:nil]) {
        EACOfflineInvalidated();
        return YES;
    }
    failed(url, transfer, @"Не удалось удалить повреждённый файл", EACManualRetry);
    return NO;
}

static void prepare(NSURL *url) {
    if (!url || atomic_load(&spotifyOnly) || !selected(url)) return;
    BOOL isCurrent = [url isEqual:currentLink];
    if (!folder || !EACValidTrackKey(url.lastPathComponent)) return;
    EACTransfer *transfer = transfers[url];
    if (transfer.task) {
        if (isCurrent) transfer.task.priority = NSURLSessionTaskPriorityHigh;
        return;
    }
    if (transfer.problem) return;
    if (!transfer) transfers[url] = transfer = [EACTransfer new];
    NSURL *local = EACLocalAudio(folder, EACSavedDirectory(), url.lastPathComponent);
    if (!local) {
        transfer.audio = NO;
        float priority = isCurrent ? NSURLSessionTaskPriorityHigh : NSURLSessionTaskPriorityLow;
        EACOfflineYield();
        requestAudio(transfer, url, priority, NO, ^(NSURL *tmp, NSString *problem, EACRecovery recovery) {
            if (transfers[url] != transfer || atomic_load(&spotifyOnly)) return;
            if (problem) {
                failed(url, transfer, problem, recovery);
            } else {
                NSString *storageError = cacheAudio(tmp, url.lastPathComponent);
                if (storageError) failed(url, transfer, storageError, EACManualRetry);
                else transfer.failures = 0;
            }
            // Look up the live positions, never the positions at request start.
            // A failed download must not block later songs during backoff.
            prepareSelected(url);
        });
        return;
    }
    if (!isCurrent && (cacheOnlyNext || ![url isEqual:queuedLinks[0]] || upcomingRevision != atomic_load(&queueRevision))) return;
    if (!sampleRate || !playing || atomic_load(&interrupted) ||
        activeOutput != atomic_load(&outputRevision)) return;
    if (!isCurrent && !EACReady() && currentLink) return;
    NSString *cacheKey = [NSString stringWithFormat:@"%@-%u", url.lastPathComponent, sampleRate];
    EACDecodedTrack *track = [decoded objectForKey:cacheKey];
    bool warm = track != nil;
    if (!track) {
        NSString *reason = nil;
        BOOL retryable = NO;
        NSData *pcm = EACDecodeAudio(local, sampleRate, &reason, &retryable);
        if (!pcm) {
            transfer.audio = YES;
            if (retryable && (!transfer.repaired || transfer.untried.count)) {
                transfer.repaired = YES;
                if (discardAudio(url, transfer)) {
                    if (isCurrent) prepare(url);
                    else dispatch_async(work, ^{ prefetch(); });
                }
            } else {
                failed(url, transfer, reason, retryable ? EACManualRetry : EACNoRetry);
            }
            return;
        }
        transfer.repaired = NO;
        transfer.untried = nil;
        [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:NSDate.date}
                                      ofItemAtPath:local.path error:nil];
        NSMutableData *marks = [NSMutableData dataWithLength:(pcm.length / 4 / EACStride) * sizeof(uint32_t)];
        EACIndex(pcm.bytes, pcm.length / 4, marks.mutableBytes);
        track = [EACDecodedTrack new];
        track.pcm = pcm;
        track.marks = marks;
        [decoded setObject:track forKey:cacheKey cost:pcm.length + marks.length];
    }
    if (!isCurrent && EACReady()) {
        stagePreview(track.pcm, sampleRate, activeTag, upcomingRevision);
    } else if (isCurrent && !EACReady() && activeTag == atomic_load(&generation)) {
        double seconds = anchor + MAX(0, NSProcessInfo.processInfo.systemUptime - stamp);
        BOOL transients = [catalog useTransientSyncForID:current source:url
                                          decodedSeconds:track.pcm.length / (4.0 * sampleRate)];
        install(track, sampleRate, seconds, activeTag, warm, transients);
        // A queue update may have arrived while this track was downloading.
        if (EACReady() && queuedLinks[0]) dispatch_async(work, ^{ prefetch(); });
    }
}

// One low-priority request alongside playback. Only the immediate successor
// is decoded, so looking further ahead does not increase the PCM cache size.
static void prefetch(void) {
    if (!folder || atomic_load(&spotifyOnly) || upcomingRevision != atomic_load(&queueRevision)) return;
    EACFileState states[EACQueueDepth] = {0};
    for (unsigned i = 0; i < EACQueueDepth; ++i) {
        NSURL *url = queuedLinks[i];
        if (!url || !EACValidTrackKey(url.lastPathComponent)) continue;
        EACTransfer *transfer = transfers[url];
        if (transfer.problem) continue;
        states[i] = transfer.task ? EACFetching :
                    EACLocalAudio(folder, EACSavedDirectory(), url.lastPathComponent) ? EACOnDisk : EACNeedsFile;
    }
    EACQueuePlan plan = EACPlanQueue(states);
    if (plan.preview && !cacheOnlyNext && (!preview || previewRevision != upcomingRevision)) prepare(queuedLinks[0]);
    if (plan.download < 0 || upcomingRevision != atomic_load(&queueRevision)) return;
    // Decoding above can start a repair. A retiring transfer can also be
    // promoted to current. Keep the second connection free for playback.
    for (NSURL *url in transfers)
        if (transfers[url].task && ![currentLink isEqual:url]) return;
    prepare(queuedLinks[plan.download]);
}

static id parseJSON(NSData *data) {
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

static NSArray *asList(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}

static NSURL *rowNamesFile(void) {
    return [folder URLByAppendingPathComponent:@"row-names-v1.json"];
}

void EACSaveRowNames(NSDictionary *names) {
    dispatch_async(indexing, ^{
        NSData *data = [NSJSONSerialization dataWithJSONObject:names options:0 error:nil];
        [data writeToURL:rowNamesFile() atomically:YES];
    });
}

static void publish(EACCatalog *index, NSDictionary *plan) {
    if (index) [index restoreRowNames:parseJSON([NSData dataWithContentsOfURL:rowNamesFile()])];
    dispatch_async(work, ^{
        NSDictionary *old = audioPlan;
        audioPlan = plan;
        if (old && ![(old[@"audio"] ?: @{}) isEqual:(plan[@"audio"] ?: @{})]) {
            [deferredAudio removeAllObjects];
            EACOfflineYield();
            // Restart failed or pending requests only when their actual
            // destinations changed. Do not disturb audio already installed.
            for (NSURL *url in transfers.allKeys) {
                if ([EACAudioCandidates(old, url) isEqual:EACAudioCandidates(plan, url)]) continue;
                [transfers[url] cancel];
                [transfers removeObjectForKey:url];
            }
        } else if (!index) return;
        if (index) {
            catalog = index;
            EACOfflineCatalog(index);
            visibleQueue = nil;
            rowSources = [NSCache new];
            rowSources.countLimit = 1024;
            catalogFailed = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ EACDisplayCatalog(index); });
            updateLinks(NO);
        }
        if (playing && !EACReady()) prepare(currentLink);
        prefetch();
    });
}

// Only the indexing queue touches this list. Manual requests join an
// in-flight launch refresh instead of racing it for the same cache file.
static NSMutableArray<EACCatalogCompletion> *catalogWaiters;

static void scheduleCatalogCheck(BOOL retry);

static void finishCatalog(EACCatalogResult result) {
    scheduleCatalogCheck(result != EACCatalogChecked);
    NSArray *callbacks = catalogWaiters;
    catalogWaiters = nil;
    if (!callbacks.count) return;
    dispatch_async(work, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            for (EACCatalogCompletion callback in callbacks) callback(result);
        });
    });
}

// A separate session keeps metadata checks independent from the audio queue.
// Refuse redirects before contacting another host, including on GitHub API calls.
@interface EACCatalogPolicy : NSObject <NSURLSessionTaskDelegate>
@end
@implementation EACCatalogPolicy
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
@end

// Only the serial indexing queue reads and changes catalog state.
static NSURLSession *catalogSession;
static NSDictionary *sources;
static double nextCatalogCheck;
static NSString *catalogDetail;
static BOOL publishedLocal;
static dispatch_source_t sourceTimer;

// One timer, rearmed after completion. Suspended apps check on resumption.
static void scheduleCatalogCheck(BOOL retry) {
    double delay = retry && !publishedLocal ? 300 : [sources[@"checkMinutes"] doubleValue] * 60;
    double remaining = nextCatalogCheck - NSProcessInfo.processInfo.systemUptime;
    if (remaining > 0) delay = MIN(delay, remaining);
    dispatch_source_set_timer(sourceTimer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, 5 * NSEC_PER_SEC);
}

static NSURLSessionDownloadTask *catalogTask(NSURLRequest *request, NSUInteger limit,
                                             void (^done)(NSData *, NSHTTPURLResponse *)) {
    return [catalogSession downloadTaskWithRequest:request completionHandler:
        ^(NSURL *tmp, NSURLResponse *response, NSError *error) {
        NSNumber *size = nil;
        [tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ?
                                  (NSHTTPURLResponse *)response : nil;
        EACRecovery recovery;
        NSString *problem = EACDownloadProblem(request.URL, http, error, size.unsignedLongLongValue, limit, &recovery);
        NSData *bytes = !problem && tmp ? [NSData dataWithContentsOfURL:tmp] : nil;
        dispatch_async(indexing, ^{ done(bytes, http); });
    }];
}

static EACDocReader readDocument = ^(NSString *path, NSUInteger limit, EACDataResult done) {
    NSURL *url = [NSURL URLWithString:path];
    if (!url) { done(nil); return; }
    NSURLRequest *request = [NSURLRequest requestWithURL:url
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [catalogTask(request, limit, ^(NSData *data, NSHTTPURLResponse *http) { done(data); }) resume];
};

// Synchronize registration and cancellation with the UI. No player or
// offline metadata enters this request, and the fallback is always a plain GET.
static NSURLSessionDownloadTask *usageTask;

_Bool EACStatisticsEnabled(void) {
    return EACUsageAllowed(NSUserDefaults.standardUserDefaults);
}

void EACSetStatisticsEnabled(_Bool enabled) {
    @synchronized (EACCatalogPolicy.class) {
        EACSetUsageAllowed(NSUserDefaults.standardUserDefaults, enabled);
        if (!enabled) [usageTask cancel];
    }
}

static EACDocReader readConfig = ^(NSString *path, NSUInteger limit, EACDataResult done) {
    if (![path isEqual:EACSourceHint()]) { readDocument(path, limit, done); return; }
    @synchronized (EACCatalogPolicy.class) {
        NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
        NSInteger day = (NSInteger)(NSDate.date.timeIntervalSince1970 / 86400);
        NSURLRequest *request = EACReserveUsage(sources, settings, day, @"@EAC_VERSION@");
        if (request) {
            usageTask = catalogTask(request, limit, ^(NSData *data, NSHTTPURLResponse *http) {
                @synchronized (EACCatalogPolicy.class) {
                    usageTask = nil;
                    if ([http.URL isEqual:request.URL] && [[http valueForHTTPHeaderField:@"X-EAC-Counted"] isEqual:@"1"])
                        EACAcknowledgeUsage(settings, day);
                }
                // The Worker can supply a hint only. The existing pinned
                // GitHub owner and revision verification remains mandatory.
                if (EACValidSources(parseJSON(data))) done(data);
                else readDocument(path, limit, done);
            });
            [usageTask resume];
            return;
        }
    }
    readDocument(path, limit, done);
};

static BOOL saveIndex(NSURL *file, NSArray *rows, NSArray *matches, NSArray *extras,
                      NSDictionary *durations, NSArray *albums, BOOL complete, NSDictionary *plan,
                      NSDictionary *counts, BOOL reserve) {
    NSDictionary *snapshot = @{@"rows":rows, @"matches":matches, @"extras":extras,
                               @"durations":durations, @"albums":albums, @"schema":@5,
                               @"sources":plan, @"counts":counts, @"reserve":@(reserve),
                               @"updated":@(complete ? NSDate.date.timeIntervalSince1970 : 0)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:snapshot options:0 error:nil];
    return [data writeToURL:file atomically:YES];
}

static void refresh(NSURL *file, NSDictionary *cache, EACCatalog *local, NSDictionary *plan, BOOL verified) {
    NSArray *rows = asList(cache[@"rows"]), *matches = asList(cache[@"matches"]);
    NSArray *oldExtras = asList(cache[@"extras"]), *oldAlbums = asList(cache[@"albums"]);
    NSDictionary *oldDurations = [cache[@"durations"] isKindOfClass:NSDictionary.class] ? cache[@"durations"] : @{};
    NSMutableDictionary *counts = [cache[@"counts"] isKindOfClass:NSDictionary.class] ?
                                  [cache[@"counts"] mutableCopy] : [NSMutableDictionary dictionary];
    BOOL change = ![plan isEqual:sources];
    NSMutableDictionary *results = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();

    dispatch_group_enter(group);
    EACFetchPair(plan, @"spotify", readDocument, ^BOOL(id first, id second) {
        if (asList(first).count < MAX(100UL, rows.count * 4 / 5) || !asList(second).count) return NO;
        EACCatalog *index = [[EACCatalog alloc] initWithRows:[first arrayByAddingObjectsFromArray:oldExtras]
                                                   matches:second durations:oldDurations];
        if (index.count < MAX(100UL, local.count * 4 / 5) ||
            index.pairCount < MAX(100UL, local.pairCount * 4 / 5)) return NO;
        // A slow secondary feed must not block first use of the trusted ID table.
        if (!publishedLocal && !change) {
            publish(index, plan);
            publishedLocal = YES;
        }
        return YES;
    }, ^(id first, id second, BOOL reserve) {
        if (first) results[@"spotify"] = @[first, second, @(reserve)];
        dispatch_group_leave(group);
    });

    NSArray *secondary = @[@"legacy", @"community"];
    for (NSString *name in secondary) {
        BOOL html = [name isEqual:@"legacy"];
        dispatch_group_enter(group);
        EACFetchPair(plan, name, readDocument, ^BOOL(id first, id second) {
            if (![first isKindOfClass:NSString.class] || ![second isKindOfClass:NSDictionary.class]) return NO;
            NSMutableDictionary *durations = [NSMutableDictionary dictionary];
            NSArray *feed = EACCommunityRows(first, second, html, durations);
            NSArray *albums = EACCommunityAlbums(first, second, html);
            NSString *key = [name stringByAppendingString:@"Albums"];
            if (feed.count < MAX(100UL, [EACNumber(counts, name) unsignedIntegerValue] * 4 / 5) ||
                albums.count < MAX(1UL, [EACNumber(counts, key) unsignedIntegerValue] * 4 / 5)) return NO;
            counts[name] = @(feed.count);
            counts[key] = @(albums.count);
            results[name] = @[feed, durations, albums];
            return YES;
        }, ^(id first, id second, BOOL reserve) {
            if (reserve) results[@"reserve"] = @YES;
            dispatch_group_leave(group);
        });
    }

    dispatch_group_notify(group, indexing, ^{
        NSArray *primary = results[@"spotify"];
        BOOL complete = primary && results[@"legacy"] && results[@"community"];
        BOOL reserve = [primary.lastObject boolValue] || [results[@"reserve"] boolValue];
        if (change && !complete) {
            // A broken edit must not strand new installations. Reuse trusted
            // routes, even if this is the first launch without a local index.
            refresh(file, cache, local, sources, NO);
            return;
        }
        if (!primary && (local.pairCount < 2 || (!results[@"legacy"] && !results[@"community"]))) {
            catalogDetail = publishedLocal ? @"Сохранённая база · нет связи" : @"Источники недоступны";
            if (!publishedLocal) dispatch_async(work, ^{ catalogFailed = YES; });
            finishCatalog(EACCatalogUnavailable);
            return;
        }

        NSArray *freshRows = primary ? primary[0] : rows;
        NSArray *freshMatches = primary ? primary[1] : matches;
        NSMutableSet *known = [NSMutableSet set];
        NSMutableArray *extra = [NSMutableArray array], *albums = [NSMutableArray array];
        NSMutableDictionary *durations = [NSMutableDictionary dictionary];
        for (id row in freshRows)
            if ([row isKindOfClass:NSDictionary.class] && [row[@"id"] isKindOfClass:NSString.class]) [known addObject:row[@"id"]];
        for (NSString *name in secondary) {
            NSArray *record = results[name];
            if (!record) continue;
            [durations addEntriesFromDictionary:record[1]];
            [albums addObjectsFromArray:record[2]];
            for (NSDictionary *row in record[0]) {
                if ([known containsObject:row[@"id"]]) continue;
                [known addObject:row[@"id"]];
                [extra addObject:row];
            }
        }
        if (!complete) {
            for (NSDictionary *entry in oldAlbums)
                if (![albums containsObject:entry]) [albums addObject:entry];
            for (NSDictionary *row in oldExtras) {
                if (![row isKindOfClass:NSDictionary.class] || ![row[@"id"] isKindOfClass:NSString.class]) continue;
                if (![known containsObject:row[@"id"]]) [extra addObject:row];
            }
            for (NSString *key in oldDurations)
                if (!durations[key]) durations[key] = oldDurations[key];
        }

        EACCatalog *fresh = [[EACCatalog alloc] initWithRows:[freshRows arrayByAddingObjectsFromArray:extra]
                                                   matches:freshMatches durations:durations];
        [fresh importAlbums:albums];
        if (fresh.count < MAX(100UL, local.count * 4 / 5) ||
            fresh.pairCount < MAX(2UL, local.pairCount * 4 / 5)) {
            if (change) { refresh(file, cache, local, sources, NO); return; }
            if (!publishedLocal) dispatch_async(work, ^{ catalogFailed = YES; });
            catalogDetail = @"Мало записей · сохранена прежняя база";
            finishCatalog(EACCatalogUnavailable);
            return;
        }
        BOOL saved = saveIndex(file, freshRows, freshMatches, extra, durations, albums, complete, plan, counts, reserve);
        // Persist the accepted revision and its records in one atomic write.
        if (change && !saved) {
            if (!publishedLocal) dispatch_async(work, ^{ catalogFailed = YES; });
            catalogDetail = @"Не удалось сохранить источники";
            finishCatalog(EACCatalogUnavailable);
            return;
        }
        sources = plan;
        if (!publishedLocal || ![freshRows isEqual:rows] || ![freshMatches isEqual:matches] ||
            ![extra isEqual:oldExtras] || ![durations isEqual:oldDurations] || ![albums isEqual:oldAlbums]) {
            publish(fresh, plan);
            publishedLocal = YES;
        } else if (change) {
            publish(nil, plan);
        }
        double hours = [plan[@"refreshHours"] doubleValue];
        nextCatalogCheck = NSProcessInfo.processInfo.systemUptime +
            (complete && saved ? hours * 3600 : [plan[@"checkMinutes"] doubleValue] * 60);
        catalogDetail = !verified ? @"Прежние источники" :
                        !complete || !saved ? @"Частичное обновление" :
                        reserve ? @"Резервная база" : @"Основные источники";
        finishCatalog(complete && saved && verified ? EACCatalogChecked : EACCatalogPartial);
    });
}

static void loadCatalog(EACCatalogCompletion manual) {
    if (catalogWaiters) {
        if (manual) [catalogWaiters addObject:[manual copy]];
        return;
    }
    catalogWaiters = [NSMutableArray array];
    if (manual) [catalogWaiters addObject:[manual copy]];
    double checkedAt = NSProcessInfo.processInfo.systemUptime;
    NSURL *old = [folder URLByAppendingPathComponent:@"catalog-v2.json"];
    NSURL *file = EACSavedIndex() ?: old;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![file isEqual:old] && ![fm fileExistsAtPath:file.path] && [fm fileExistsAtPath:old.path] &&
        ![fm moveItemAtURL:old toURL:file error:nil]) file = old;

    // Publish the last usable index before any network request, including in airplane mode.
    NSDictionary *(^snapshot)(void) = ^NSDictionary *{
        id raw = parseJSON([NSData dataWithContentsOfURL:file]);
        if ([raw isKindOfClass:NSDictionary.class] && (asList(raw[@"rows"]).count || asList(raw[@"extras"]).count))
            return raw;
        return @{@"rows":asList(parseJSON([NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"merged.json"]])),
                 @"matches":asList(parseJSON([NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"spotify-matches.json"]]))};
    };
    EACCatalog *(^index)(NSDictionary *) = ^EACCatalog *(NSDictionary *cache) {
        NSArray *rows = [asList(cache[@"rows"]) arrayByAddingObjectsFromArray:asList(cache[@"extras"])];
        NSDictionary *durations = [cache[@"durations"] isKindOfClass:NSDictionary.class] ? cache[@"durations"] : @{};
        EACCatalog *local = [[EACCatalog alloc] initWithRows:rows matches:asList(cache[@"matches"]) durations:durations];
        [local importAlbums:asList(cache[@"albums"])];
        return local;
    };
    NSDictionary *initial = publishedLocal ? nil : snapshot();
    EACCatalog *local = initial ? index(initial) : nil;
    if (!sources) {
        NSDictionary *defaults = EACDefaultSources();
        sources = EACValidSources(initial[@"sources"]) ? initial[@"sources"] : defaults;
        // The original bundled v1 had no audio field. Its upstream-only
        // behavior is identical to v2. Never replace custom owner routes.
        if (!sources[@"audio"] && EACOnlyAudioChanged(sources, defaults)) sources = defaults;
    }
    if (local.count) {
        publish(local, sources);
        publishedLocal = YES;
        double age = NSDate.date.timeIntervalSince1970 - [EACNumber(initial, @"updated") doubleValue];
        double lifetime = [sources[@"refreshHours"] doubleValue] * 3600;
        BOOL same = !initial[@"sources"] || [initial[@"sources"] isEqual:sources];
        if (same && [initial[@"schema"] isEqual:@5] && asList(initial[@"rows"]).count && local.pairCount > 1 && age >= 0 && age < lifetime)
            nextCatalogCheck = checkedAt + lifetime - age;
        catalogDetail = [initial[@"reserve"] boolValue] ? @"Резервная база" : @"Сохранённая база";
    }
    EACCheckSources(sources, readConfig, ^(NSDictionary *plan, BOOL verified) {
        NSDictionary *cache = initial;
        if (verified && publishedLocal && EACOnlyAudioChanged(sources, plan)) {
            // A storage outage may also affect the metadata hosts. An
            // owner-approved audio-only edit needs no new metadata. Keep
            // the index and its original freshness deadline intact.
            cache = cache ?: snapshot();
            if ([cache[@"schema"] isEqual:@5] && asList(cache[@"rows"]).count) {
                NSMutableDictionary *updated = [cache mutableCopy];
                updated[@"sources"] = plan;
                NSData *data = [NSJSONSerialization dataWithJSONObject:updated options:0 error:nil];
                if (![data writeToURL:file atomically:YES]) {
                    catalogDetail = @"Не удалось сохранить адреса аудио";
                    finishCatalog(EACCatalogUnavailable);
                    return;
                }
                cache = updated;
                sources = plan;
                publish(nil, plan);
                catalogDetail = @"Адреса аудио обновлены";
            }
        }
        if (!catalogWaiters.count && [sources isEqual:plan] && nextCatalogCheck > checkedAt) {
            if (!verified) catalogDetail = @"Прежние источники";
            finishCatalog(verified ? EACCatalogChecked : EACCatalogPartial);
            return;
        }
        cache = cache ?: snapshot();
        refresh(file, cache, local ?: index(cache), plan, verified);
    });
}

static void startCatalog(void) {
    NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPCookieStorage = nil;
    cfg.URLCredentialStorage = nil;
    cfg.HTTPShouldSetCookies = NO;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    cfg.timeoutIntervalForRequest = 10;
    cfg.timeoutIntervalForResource = 25;
    catalogSession = [NSURLSession sessionWithConfiguration:cfg delegate:[EACCatalogPolicy new] delegateQueue:nil];
    sourceTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, indexing);
    dispatch_source_set_event_handler(sourceTimer, ^{ loadCatalog(nil); });
    dispatch_resume(sourceTimer);
    loadCatalog(nil);
}

static void updateRate(void) {
    double rate = AVAudioSession.sharedInstance.sampleRate;
    unsigned next = rate == 48000 || rate == 44100 ? (unsigned)rate : 0;
    if (sampleRate != next) {
        // A conversion failure at 48 kHz need not apply to a new 44.1 kHz route.
        for (EACTransfer *transfer in transfers.allValues) {
            if (transfer.audio && !transfer.task) {
                transfer.problem = nil;
                transfer.retryID = 0;
            }
        }
        atomic_store(&ready, false);
    }
    sampleRate = next;
}

// A Bluetooth/CarPlay route can announce itself before its sample rate settles.
// Re-read on the worker, never from the audio thread or a continuous timer.
static void refreshOutput(unsigned revision, unsigned attempt) {
    if (revision != atomic_load(&outputRevision)) return;
    activeOutput = revision;
    unsigned previousRate = sampleRate;
    updateRate();
    if (!attempt || previousRate != sampleRate) install(nil, 0, 0, activeTag, false, false);
    if (atomic_load(&interrupted)) return;
    if (playing && sampleRate && !EACReady()) prepare(currentLink);
    static const unsigned delaysMS[] = {200, 600, 1500};
    if (attempt < sizeof delaysMS / sizeof *delaysMS) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delaysMS[attempt] * NSEC_PER_MSEC), work, ^{
            refreshOutput(revision, attempt + 1);
        });
    }
}

typedef enum { RouteChanged, SessionStopped, SessionReturned } OutputEvent;
static void outputEvent(OutputEvent event) {
    @synchronized (work) {
        unsigned revision = atomic_fetch_add(&outputRevision, 1) + 1;
        atomic_store(&ready, false);
        if (event != RouteChanged) atomic_store(&interrupted, event == SessionStopped);
        dispatch_async(work, ^{
            // Only a player report can restore playing. Never resume Spotify here.
            if (event == SessionStopped) {
                playing = NO;
                playerPhase = EACPaused;
            }
            refreshOutput(revision, 0);
        });
    }
}

static void initialize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        atomic_store(&spotifyOnly, [NSUserDefaults.standardUserDefaults boolForKey:modeKey]);
        work = dispatch_queue_create("com.roylax1337.eac.native", DISPATCH_QUEUE_SERIAL);
        dispatch_async(work, ^{
            NSArray *saved = [NSUserDefaults.standardUserDefaults stringArrayForKey:exclusionsKey];
            excludedIDs = [NSMutableSet setWithArray:saved ?: @[]];
            excludedNames = [[NSUserDefaults.standardUserDefaults dictionaryForKey:namesKey] mutableCopy]
                            ?: [NSMutableDictionary new];
            NSFileManager *fm = NSFileManager.defaultManager;
            folder = [[fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject
                      URLByAppendingPathComponent:@"EACNative" isDirectory:YES];
            if (!folder || ![fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]) {
                catalogFailed = YES;
                return;
            }
            decoded = [NSCache new];
            decoded.countLimit = 2;
            decoded.totalCostLimit = 80 * 1024 * 1024;
            transfers = [NSMutableDictionary dictionary];
            diskLimit = megabyte * EACCacheSizeMB([NSUserDefaults.standardUserDefaults integerForKey:diskKey]);
            EACMakeRoom(folder, [NSSet set], diskLimit, 0);
            indexing = dispatch_queue_create("com.roylax1337.eac.catalog", DISPATCH_QUEUE_SERIAL);
            NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
            cfg.timeoutIntervalForResource = 35;
            cfg.HTTPMaximumConnectionsPerHost = 2;
            cfg.HTTPCookieStorage = nil;
            cfg.HTTPShouldSetCookies = NO;
            cfg.URLCredentialStorage = nil;
            session = [NSURLSession sessionWithConfiguration:cfg delegate:[EACCatalogPolicy new] delegateQueue:nil];
            deferredAudio = [NSMutableDictionary dictionary];
            EACOfflineInit(work, folder, excludedIDs);
            updateRate();
            dispatch_async(indexing, ^{ startCatalog(); });
            NSNotificationCenter *events = NSNotificationCenter.defaultCenter;
            [events addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) { outputEvent(RouteChanged); }];
            [events addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) {
                    NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
                    if (type) outputEvent(type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan
                                          ? SessionStopped : SessionReturned);
                }];
            [events addObserverForName:AVAudioSessionMediaServicesWereLostNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) { outputEvent(SessionStopped); }];
            [events addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) { outputEvent(SessionReturned); }];
        });
    });
}

dispatch_queue_t EACOfflineWorker(void) {
    initialize();
    return work;
}

bool EACReplacementEnabled(void) {
    initialize();
    return !atomic_load(&spotifyOnly);
}

// UI actions run on the main queue. Close the render gate immediately,
// discard the old lock, then acquire a fresh one at the live playhead.
void EACSetReplacementEnabled(bool enabled) {
    initialize();
    if (enabled == !atomic_load(&spotifyOnly)) return;
    atomic_store(&ready, false);
    atomic_store(&spotifyOnly, !enabled);
    [NSUserDefaults.standardUserDefaults setBool:!enabled forKey:modeKey];
    dispatch_async(work, ^{
        install(nil, 0, 0, activeTag, false, false);
        EACOfflineMode(enabled && !atomic_load(&spotifyOnly));
        if (!enabled || atomic_load(&spotifyOnly)) {
            for (EACTransfer *transfer in transfers.allValues) [transfer cancel];
            [transfers removeAllObjects];
            return;
        }
        updateRate();
        if (playing) prepare(currentLink);
        prefetch();
    });
}

// Apply all changes on the same queue as track switches and downloads.
// Removing unrelated entries must never reset the running audio synchronizer.
static void removeExclusions(NSArray<NSString *> *keys) {
    NSSet *removed = [NSSet setWithArray:keys];
    if (![removed intersectsSet:excludedIDs]) return;
    BOOL refreshCurrent = current && [excludedIDs containsObject:current] && [removed containsObject:current];
    [excludedIDs minusSet:removed];
    [excludedNames removeObjectsForKeys:keys];
    [NSUserDefaults.standardUserDefaults setObject:excludedIDs.allObjects forKey:exclusionsKey];
    [NSUserDefaults.standardUserDefaults setObject:excludedNames forKey:namesKey];
    if (!refreshCurrent && !visibleQueue.count && !queued.count) return;
    updateLinks(NO);
    if (refreshCurrent && playing && !EACReady()) prepare(currentLink);
    prefetch();
}

void EACRemoveExclusions(NSArray<NSString *> *keys) {
    initialize();
    NSArray *snapshot = [keys copy];
    dispatch_async(work, ^{ removeExclusions(snapshot); });
}

void EACReadExclusions(void (^completion)(NSArray<NSDictionary<NSString *, NSString *> *> *)) {
    initialize();
    dispatch_async(work, ^{
        NSMutableArray *rows = [NSMutableArray arrayWithCapacity:excludedIDs.count];
        for (NSString *key in excludedIDs) {
            NSDictionary *name = excludedNames[key] ?: [catalog displayNameForID:key];
            [rows addObject:@{@"id":key, @"title":name[@"title"] ?: @"", @"artist":name[@"artist"] ?: @""}];
        }
        NSArray *snapshot = [rows copy];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(snapshot); });
    });
}

void EACSetTrackExcluded(NSString *key, bool excluded) {
    initialize();
    dispatch_async(work, ^{
        // A menu can stay open across a skip. Never apply it to the next song.
        if (key.length != 22 || ![key isEqual:current] || activeTag != atomic_load(&generation) ||
            [excludedIDs containsObject:key] == excluded) return;
        if (!excluded) { removeExclusions(@[key]); return; }
        [excludedIDs addObject:key];
        EACOfflineExcluded(key);
        updateLinks(NO); // Also drops installed PCM and any queued preview for this ID.
        [NSUserDefaults.standardUserDefaults setObject:excludedIDs.allObjects forKey:exclusionsKey];
        prefetch();
    });
}

void EACReadCache(void (^completion)(unsigned, uint64_t, unsigned)) {
    initialize();
    dispatch_async(work, ^{
        unsigned limit = (unsigned)(diskLimit / megabyte);
        NSURL *directory = folder;
        // A read-only estimate when opening settings, never on a player tick.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            EACCacheStats stats = EACMeasureCache(directory);
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(limit ?: 256, stats.bytes, stats.tracks);
            });
        });
    });
}

void EACSetCacheLimit(unsigned limitMB) {
    initialize();
    dispatch_async(work, ^{
        if (!folder || EACCacheSizeMB(limitMB) != limitMB) return;
        uint64_t previous = diskLimit;
        diskLimit = megabyte * limitMB;
        [NSUserDefaults.standardUserDefaults setInteger:limitMB forKey:diskKey];
        if (diskLimit < previous) EACMakeRoom(folder, protectedFiles(), diskLimit, 0);
    });
}

void EACRetryAudio(NSString *key, NSUInteger retryID) {
    initialize();
    dispatch_async(work, ^{
        if (!retryID || !currentLink || ![current isEqual:key] || atomic_load(&spotifyOnly) ||
            activeTag != atomic_load(&generation)) return;
        EACTransfer *transfer = transfers[currentLink];
        if (transfer.retryID != retryID || transfer.task) return;
        if (transfer.audio && !discardAudio(currentLink, transfer)) return;
        transfer.problem = nil;
        transfer.retryID = 0;
        transfer.retryAt = 0;
        transfer.failures = 0;
        prepare(currentLink);
    });
}

// Read the worker's selection, never the prefetched track. No UI work,
// allocation or dispatch from EACRender.
static EACPhase currentPhase(void) {
    if (atomic_load(&spotifyOnly)) return EACSpotifyOnly;
    if (current && [excludedIDs containsObject:current]) return EACExcluded;
    if (atomic_load(&interrupted)) return EACPaused;
    if (activeTag != atomic_load(&generation)) return EACWaiting;
    if (!playing || playerPhase == EACPaused) return playerPhase;
    if (!catalog) return EACWaiting;
    if (!currentLink) return EACMissing;
    EACTransfer *transfer = transfers[currentLink];
    if (transfer.task || transfer.retryAt) return EACDownloading;
    if (transfer.problem) return transfer.audio ? EACDecodeFailed : EACDownloadFailed;
    if (!sampleRate || activeOutput != atomic_load(&outputRevision) || !EACReady()) return EACWaitingAudio;
    uint64_t stamp = atomic_load(&renderStamp);
    if (!stamp || clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - (stamp & ~UINT64_C(1)) > 500 * NSEC_PER_MSEC)
        return EACWaitingAudio;
    return (stamp & 1) ? EACReplacing : EACSyncing;
}

EACPhase EACOfflinePlaybackPhase(void) {
    return currentPhase();
}

void EACReadCatalogSource(void (^completion)(NSString *, NSString *)) {
    initialize();
    dispatch_async(work, ^{
        if (!indexing) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(@"Каталог недоступен", nil); });
            return;
        }
        dispatch_async(indexing, ^{
            NSString *summary = [NSString stringWithFormat:@"%@ · v%lu · %@ ч",
                catalogDetail ?: @"Загрузка источников", (unsigned long)EACSourceRevision(sources), sources[@"refreshHours"]];
            NSString *host = EACStatisticsHost(sources);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(summary, host); });
        });
    });
}

void EACRefreshCatalog(EACCatalogCompletion completion) {
    initialize();
    dispatch_async(work, ^{
        if (!indexing) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(EACCatalogUnavailable); });
            return;
        }
        dispatch_async(indexing, ^{ loadCatalog(completion); });
    });
}

static EACTransferInfo *transferInfo(EACStatus status) {
    if (status.catalogCount < 0) {
        EACTransferInfo *info = [EACTransferInfo new];
        info.catalogRetry = indexing != nil;
        info.reason = indexing ? @"Не удалось загрузить каталог" : @"Кеш недоступен для записи";
        return info;
    }
    EACTransfer *transfer = currentLink ? transfers[currentLink] : nil;
    if (!transfer || (!transfer.task && !transfer.problem)) return nil;
    EACTransferInfo *info = [EACTransferInfo new];
    info.reason = transfer.problem;
    info.retryID = transfer.retryID;
    double now = NSProcessInfo.processInfo.systemUptime;
    if (transfer.retryAt) {
        info.signal = -1; // Countdown, not a transfer speed.
        int seconds = MAX(1, (int)ceil(transfer.retryAt - now));
        info.caption = [NSString stringWithFormat:@"Повтор через %d с", seconds];
    } else if (transfer.task) {
        int64_t received = transfer.task.countOfBytesReceived;
        int64_t expected = transfer.task.countOfBytesExpectedToReceive;
        if (expected <= 0) expected = transfer.task.response.expectedContentLength;
        EACMeasureSpeed(&transfer->meter, received, now);
        info.caption = EACProgressText(received, expected, transfer->meter.speed);
        info.signal = EACSignal(transfer->meter.speed);
    }
    return info;
}

void EACReadStatus(void (^completion)(EACStatus, NSString *, int)) {
    EACReadPlayerStatus(^(EACStatus status, NSString *key, bool excluded, bool available, EACTransferInfo *info) {
        BOOL show = status.phase == EACDownloading || status.phase == EACDownloadFailed ||
                    status.phase == EACDecodeFailed || status.catalogCount < 0;
        completion(status, show ? (info.caption ?: info.reason) : nil, show ? info.signal : 0);
    });
}

void EACReadPlayerStatus(void (^completion)(EACStatus, NSString *, bool, bool, EACTransferInfo *)) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion((EACStatus){0, EACConflict}, nil, false, false, nil); });
        return;
    }
    initialize();
    dispatch_async(work, ^{
        int count = catalog ? (int)catalog.count : (catalogFailed ? -1 : 0);
        EACStatus snapshot = {count, currentPhase()};
        NSString *key = activeTag == atomic_load(&generation) ? current : nil;
        EACTransferInfo *transfer = (key || count < 0) ? transferInfo(snapshot) : nil;
        bool available = key && currentAvailable;
        bool excluded = key && [excludedIDs containsObject:key];
        dispatch_async(dispatch_get_main_queue(), ^{
            EACStatus visible = snapshot;
            // Some pauses only stop delivery of buffers. Consult Now Playing
            // on main, only for this exact track and never for audio control.
            if (key && (snapshot.phase == EACWaitingAudio || snapshot.phase == EACWaiting ||
                        snapshot.phase == EACUnsupported)) {
                NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
                NSNumber *rate = info[MPNowPlayingInfoPropertyPlaybackRate];
                if ([rate isKindOfClass:NSNumber.class] && rate.doubleValue == 0 &&
                    [key isEqual:EACRowID(info[MPNowPlayingInfoPropertyExternalContentIdentifier])])
                    visible.phase = EACPaused;
            }
            completion(visible, key, excluded, available, transfer);
        });
    });
}

// Call while synchronized on work. Coalesce duplicate reports from the
// observer and the player state without invalidating a live preview.
static void observeQueue(NSArray<NSDictionary *> *snapshot) {
    static NSArray *last;
    if (!snapshot || [snapshot isEqual:last]) return;
    last = snapshot;
    unsigned revision = atomic_fetch_add(&queueRevision, 1) + 1;
    dispatch_async(work, ^{
        if (revision != atomic_load(&queueRevision)) return;
        upcomingRevision = revision;
        priorQueue = queued;
        visibleQueue = nil;
        queued = EACMergeQueue(snapshot, priorQueue);
        updateLinks(YES);
        prefetch();
    });
}

void EACObserveState(id state) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) return;
    initialize();
    id track = EACField(state, @"track");
    NSString *key = EACTrackID(track);
    NSNumber *pos = EACNumber(state, @"position"), *duration = EACNumber(state, @"duration");
    NSDictionary *info = key ? EACMetadata(track, duration) : nil;
    double seconds = pos.doubleValue / (duration.doubleValue > 10000 || pos.doubleValue > 10000 ? 1000 : 1);
    NSNumber *speed = EACNumber(state, @"playbackSpeed");
    NSNumber *isPlaying = EACNumber(state, @"isPlaying");
    // Pausing can zero the rate before isPlaying changes, or omit position.
    // A reported pause closes the audio gate even if isPlaying is stale.
    BOOL paused = (isPlaying && !isPlaying.boolValue) || (speed && speed.doubleValue == 0) ||
                  EACNumber(state, @"isPaused").boolValue;
    BOOL play = !paused && key && isPlaying.boolValue && pos &&
                isfinite(seconds) && seconds >= 0 && seconds < 86400 &&
                (!speed || speed.doubleValue == 1);
    NSArray *next = EACQueueSnapshot(state);
    double now = NSProcessInfo.processInfo.systemUptime;
    @synchronized (work) {
        static NSString *last;
        static double lastSeconds, lastStamp;
        static BOOL lastPlay;
        BOOL changed = ![key isEqual:last] || play != lastPlay ||
            fabs(seconds - lastSeconds - (lastPlay ? now - lastStamp : 0)) > .4;
        last = key;
        lastPlay = play;
        lastStamp = now;
        lastSeconds = seconds;
        if (changed) {
            atomic_fetch_add(&generation, 1);
            atomic_store(&ready, false);
        }
        unsigned tag = atomic_load(&generation);
        dispatch_async(work, ^{
            if (tag != atomic_load(&generation)) return;
            activeTag = tag;
            BOOL switched = ![key isEqual:current];
            NSDictionary *prior = switched ? (EACQueuedInfo(queued, key) ?: EACQueuedInfo(priorQueue, key)) : currentInfo;
            if (switched) visibleQueue = nil;
            if (switched && key) priorQueue = nil;
            NSDictionary *snapshot = EACTrackInfo(key, info, key, prior);
            BOOL relink = switched || (snapshot != currentInfo && ![currentInfo isEqual:snapshot]);
            if (relink) {
                currentInfo = snapshot;
                current = key;
                updateLinks(NO);
            }
            playing = play;
            playerPhase = paused ? EACPaused : !key ? EACUnknownTrack :
                          speed && speed.doubleValue != 1 ? EACUnsupported : EACWaiting;
            anchor = seconds;
            stamp = now;
            if (!play) {
                install(nil, 0, 0, tag, false, false);
                if (relink) prefetch();
                return;
            }
            updateRate();
            if (!EACReady()) prepare(currentLink);
            if (relink || changed) prefetch();
        });
        observeQueue(next);
    }
}

void EACQueueChanged(id queue) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) return;
    initialize();
    NSArray *next = EACQueueSnapshot(queue);
    @synchronized (work) { observeQueue(next); }
}
