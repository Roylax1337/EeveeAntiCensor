#import "EACNative.h"
#import "EACQueue.h"
#import "EACSync.h"
#import "EACCatalog.h"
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
@interface EACTransfer : NSObject {
@public
    EACMeter meter;
}
@property(nonatomic, strong) NSURLSessionDownloadTask *task;
@property(nonatomic, copy) NSString *problem;
@property(nonatomic) BOOL audio, repaired;
@property(nonatomic) NSUInteger retirement;
@property(nonatomic) unsigned failures;
@property(nonatomic) NSUInteger retryID;
@property(nonatomic) double retryAt;
@end
@implementation EACTransfer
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
                [transfer.task cancel];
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
                [transfer.task cancel];
                [transfers removeObjectForKey:url];
                prefetch();
            });
            continue;
        }
        [transfer.task cancel];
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

static NSURLSessionDownloadTask *request(NSURL *url, NSUInteger limit, float priority, dispatch_queue_t queue, BOOL wifiOnly,
                                         void (^done)(NSURL *, NSString *, EACRecovery)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    if (wifiOnly) {
        request.allowsCellularAccess = NO;
        request.allowsExpensiveNetworkAccess = NO;
    }
    NSURLSessionDownloadTask *task = [session downloadTaskWithRequest:request completionHandler:
        ^(NSURL *tmp, NSURLResponse *response, NSError *error) {
        NSNumber *size = nil;
        [tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ?
                                  (NSHTTPURLResponse *)response : nil;
        EACRecovery recovery;
        NSString *problem = EACDownloadProblem(url, http, error, size.unsignedLongLongValue, limit, &recovery);
        // The temporary URL is valid only inside the session completion handler.
        dispatch_sync(queue, ^{ done(problem ? nil : tmp, problem, recovery); });
    }];
    task.priority = priority;
    [task resume];
    return task;
}

BOOL EACPlayerDownloading(void) {
    for (EACTransfer *transfer in transfers.allValues)
        if (transfer.task) return YES;
    return NO;
}

NSURLSessionDownloadTask *EACOfflineFetch(NSURL *url, BOOL wifiOnly,
                                         void (^done)(NSURL *, NSString *, EACRecovery)) {
    return request(url, 20 * megabyte, NSURLSessionTaskPriorityLow, work, wifiOnly, done);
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
        transfer->meter = (EACMeter){.stamp = NSProcessInfo.processInfo.systemUptime, .speed = -1};
        transfer.audio = NO;
        float priority = isCurrent ? NSURLSessionTaskPriorityHigh : NSURLSessionTaskPriorityLow;
        EACOfflineYield();
        transfer.task = request(url, 20 * megabyte, priority, work, NO, ^(NSURL *tmp, NSString *problem, EACRecovery recovery) {
            transfer.task = nil;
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
            if (retryable && !transfer.repaired) {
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

// Reading manifests, indexing thousands of titles and refreshing the disk
// snapshot must not hold up an ID change, pause or preloaded handoff.
static void fetchDocuments(NSDictionary<NSString *, NSString *> *paths,
                           void (^complete)(NSDictionary<NSString *, NSData *> *)) {
    dispatch_group_t group = dispatch_group_create();
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (NSString *name in paths) {
        NSURL *url = [NSURL URLWithString:[@"https://raw.githubusercontent.com/"
                                           stringByAppendingString:paths[name]]];
        dispatch_group_enter(group);
        request(url, 4000000, NSURLSessionTaskPriorityDefault, indexing, NO, ^(NSURL *tmp, NSString *problem, EACRecovery recovery) {
            NSData *data = tmp ? [NSData dataWithContentsOfURL:tmp] : nil;
            if (data) files[name] = data;
            dispatch_group_leave(group);
        });
    }
    dispatch_group_notify(group, indexing, ^{ complete(files); });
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

static void publish(EACCatalog *index) {
    [index restoreRowNames:parseJSON([NSData dataWithContentsOfURL:rowNamesFile()])];
    dispatch_async(work, ^{
        catalog = index;
        EACOfflineCatalog(index);
        visibleQueue = nil;
        rowSources = [NSCache new];
        rowSources.countLimit = 1024;
        catalogFailed = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ EACDisplayCatalog(index); });
        updateLinks(NO);
        if (playing && !EACReady()) prepare(currentLink);
        prefetch();
    });
}

// Only the indexing queue touches this list. Manual requests join an
// in-flight launch refresh instead of racing it for the same cache file.
static NSMutableArray<EACCatalogCompletion> *catalogWaiters;

static void finishCatalog(EACCatalogResult result) {
    NSArray *callbacks = catalogWaiters;
    catalogWaiters = nil;
    if (!callbacks.count) return;
    dispatch_async(work, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            for (EACCatalogCompletion callback in callbacks) callback(result);
        });
    });
}

static BOOL saveIndex(NSURL *file, NSArray *rows, NSArray *matches, NSArray *extras,
                      NSDictionary *durations, NSArray *albums, BOOL complete) {
    NSDictionary *snapshot = @{@"rows":rows, @"matches":matches, @"extras":extras,
                               @"durations":durations, @"albums":albums, @"schema":@5,
                               @"updated":@(complete ? NSDate.date.timeIntervalSince1970 : 0)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:snapshot options:0 error:nil];
    return [data writeToURL:file atomically:YES];
}

static void refreshCommunity(NSURL *file, NSArray *rows, NSArray *matches, NSArray *oldExtras,
                             NSDictionary *oldDurations, NSArray *oldAlbums, BOOL primaryOK) {
    fetchDocuments(@{
        @"html":@"Hazzz895/FckCensorData/refs/heads/main/README.md",
        @"legacy":@"Hazzz895/FckCensorData/refs/heads/main/list_v2.json",
        @"markdown":@"fcensor-data/FkCensorData/refs/heads/main/README.md",
        @"stores":@"fcensor-data/FkCensorData/refs/heads/main/list_v2.json"
    }, ^(NSDictionary *files) {
        NSMutableDictionary *durations = [NSMutableDictionary dictionary];
        BOOL complete = primaryOK;
        BOOL anySource = primaryOK;
        NSMutableSet *known = [NSMutableSet set];
        NSMutableArray *extra = [NSMutableArray array];
        NSMutableArray *albums = [NSMutableArray array];
        for (id row in rows)
            if ([row isKindOfClass:NSDictionary.class] && row[@"id"]) [known addObject:row[@"id"]];
        for (NSString *name in @[@"html", @"markdown"]) {
            BOOL html = [name isEqual:@"html"];
            NSString *readme = files[name] ? [[NSString alloc] initWithData:files[name] encoding:NSUTF8StringEncoding] : nil;
            id manifest = parseJSON(files[html ? @"legacy" : @"stores"]);
            NSArray *feed = EACCommunityRows(readme, manifest, html, durations);
            if (feed.count) [albums addObjectsFromArray:EACCommunityAlbums(readme, manifest, html)];
            if (!readme.length || !feed.count) complete = NO;
            if (feed.count) anySource = YES;
            for (NSDictionary *row in feed) {
                if ([known containsObject:row[@"id"]]) continue;
                [known addObject:row[@"id"]];
                [extra addObject:row];
            }
        }
        if (!anySource) { finishCatalog(EACCatalogUnavailable); return; }
        // Keep the last working records on a partial fetch. A successful
        // refresh can also retire entries that the sources have removed.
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
        BOOL saved = saveIndex(file, rows, matches, extra, durations, albums, complete);
        if (![extra isEqual:oldExtras] || ![durations isEqual:oldDurations] || ![albums isEqual:oldAlbums]) {
            EACCatalog *fresh = [[EACCatalog alloc] initWithRows:[rows arrayByAddingObjectsFromArray:extra]
                                                        matches:matches durations:durations];
            [fresh importAlbums:albums];
            publish(fresh);
        }
        finishCatalog(complete && saved ? EACCatalogChecked : EACCatalogPartial);
    });
}

static void loadCatalog(EACCatalogCompletion manual) {
    if (catalogWaiters) {
        if (manual) [catalogWaiters addObject:[manual copy]];
        return;
    }
    // Keep the index usable after iOS purges Caches. Migrate once on upgrade.
    NSURL *old = [folder URLByAppendingPathComponent:@"catalog-v2.json"];
    NSURL *file = EACSavedIndex() ?: old;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![file isEqual:old] && ![fm fileExistsAtPath:file.path] && [fm fileExistsAtPath:old.path] &&
        ![fm moveItemAtURL:old toURL:file error:nil]) file = old;
    id cache = parseJSON([NSData dataWithContentsOfURL:file]);
    if (![cache isKindOfClass:NSDictionary.class]) cache = @{};
    NSArray *rows = asList(cache[@"rows"]), *matches = asList(cache[@"matches"]);
    NSArray *extra = asList(cache[@"extras"]), *albums = asList(cache[@"albums"]);
    NSDictionary *durations = [cache[@"durations"] isKindOfClass:NSDictionary.class] ? cache[@"durations"] : @{};
    if (!rows.count) {
        rows = asList(parseJSON([NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"merged.json"]]));
        matches = asList(parseJSON([NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"spotify-matches.json"]]));
    }
    EACCatalog *local = [[EACCatalog alloc] initWithRows:[rows arrayByAddingObjectsFromArray:extra] matches:matches durations:durations];
    [local importAlbums:albums];
    if (local.count && !manual) {
        publish(local);
        double age = NSDate.date.timeIntervalSince1970 - [EACNumber(cache, @"updated") doubleValue];
        // Keep the old snapshot usable offline, but fetch album membership on upgrade.
        if ([cache[@"schema"] isEqual:@5] && durations.count && local.pairCount > 1 &&
            age >= 0 && age < 12*3600) return;
    }
    catalogWaiters = [NSMutableArray array];
    if (manual) [catalogWaiters addObject:[manual copy]];
    fetchDocuments(@{
        @"rows":@"Kochan29k/spotify-anticensor-addons/refs/heads/main/data/merged.json",
        @"matches":@"Kochan29k/spotify-anticensor-addons/refs/heads/main/data/spotify-matches.json"
    }, ^(NSDictionary *files) {
        NSArray *newRows = asList(parseJSON(files[@"rows"]));
        NSArray *newMatches = asList(parseJSON(files[@"matches"]));
        EACCatalog *index = [[EACCatalog alloc] initWithRows:[newRows arrayByAddingObjectsFromArray:extra] matches:newMatches durations:durations];
        [index importAlbums:albums];
        if (newRows.count < 100 || !newMatches.count ||
            index.count < MAX(100UL, local.count * 4 / 5) ||
            index.pairCount < MAX(2UL, local.pairCount * 4 / 5)) {
            dispatch_async(work, ^{ catalogFailed = YES; });
            // Continue with the cached ID table and its rejection list if
            // the independent community feed is reachable during an outage.
            if (local.pairCount > 1) refreshCommunity(file, rows, matches, extra, durations, albums, NO);
            else finishCatalog(EACCatalogUnavailable);
            return;
        }
        if (![rows isEqual:newRows] || ![matches isEqual:newMatches]) {
            // Publish the primary feed immediately. Until both community
            // sources finish, a relaunch should still retry the update.
            saveIndex(file, newRows, newMatches, extra, durations, albums, NO);
            publish(index);
        }
        refreshCommunity(file, newRows, newMatches, extra, durations, albums, YES);
    });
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
            session = [NSURLSession sessionWithConfiguration:cfg];
            EACOfflineInit(work, folder, excludedIDs);
            updateRate();
            dispatch_async(indexing, ^{ loadCatalog(nil); });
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
            for (EACTransfer *transfer in transfers.allValues) [transfer.task cancel];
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

// Read only when the settings page is open. Do not equate catalog hits
// with files on disk or mix prefetch progress with the playing song.
void EACReadPrefetch(void (^completion)(NSString *)) {
    initialize();
    dispatch_async(work, ^{
        NSUInteger count = MAX(queued.count, visibleQueue.count);
        unsigned files = 0, cached = 0, unknown = 0;
        BOOL downloading = NO, problem = NO;
        for (unsigned i = 0; i < EACQueueDepth; ++i) {
            NSURL *url = queuedLinks[i];
            if (!url) {
                if (i < queued.count && !queued[i][@"info"] && ![excludedIDs containsObject:queued[i][@"id"] ?: @""])
                    ++unknown;
                continue;
            }
            ++files;
            EACTransfer *transfer = transfers[url];
            if (transfer.task) downloading = YES;
            else if (transfer.problem) problem = YES;
            else if (EACLocalAudio(folder, EACSavedDirectory(), url.lastPathComponent)) ++cached;
        }
        NSString *summary;
        if (atomic_load(&spotifyOnly)) summary = @"Автоподмена выключена";
        else if (!catalog) summary = @"Ожидание каталога";
        else if (!count) summary = @"Очередь недоступна или пуста";
        else if (!files) summary = unknown ? @"Не хватает данных о треках" : @"Нет доступных замен в очереди";
        else {
            NSString *state = downloading ? @"Загрузка" : problem ? @"Ошибка загрузки" :
                              visibleQueue.count ? @"Экран очереди" : @"Очередь Spotify";
            summary = [NSString stringWithFormat:@"%@ · в кеше %u из %u", state, cached, files];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(summary); });
    });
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
