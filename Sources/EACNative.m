#import "EACNative.h"
#import "EACSync.h"
#import "EACCatalog.h"
#import "EACStorage.h"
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
static unsigned upcomingRevision;
static unsigned installed;
static EACDecodedTrack *owner;
static NSData *preview;
static EACSync cursor;
static NSString *current, *upcoming;
static NSURL *currentLink, *upcomingLink;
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
        cursor.next = preview.bytes;
        cursor.nextFrames = (unsigned)(preview.length / 4);
        cursor.nextTrim = quiet > start / 4 ? quiet - (unsigned)(start / 4) : 0;
        cursor.revision = revision;
    }
    atomic_flag_clear(&busy);
}

static id field(id obj, NSString *key) {
    @try {
        id value = nil;
        if ([obj isKindOfClass:NSDictionary.class]) value = obj[key];
        else if ([obj respondsToSelector:NSSelectorFromString(key)]) value = [obj valueForKey:key];
        if (value != NSNull.null) return value;
    } @catch (NSException *exception) {}
    return nil;
}

static NSNumber *number(id obj, NSString *key) {
    id value = field(obj, key);
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

static NSString *trackID(id obj) {
    if ([number(obj, @"isAd") boolValue] || [number(obj, @"isPodcast") boolValue] ||
        [number(obj, @"isEpisode") boolValue] || [number(obj, @"isLocal") boolValue]) return nil;
    id uri = field(obj, @"URI") ?: field(obj, @"uri");
    id plain = [uri isKindOfClass:NSString.class] ? uri : field(uri, @"absoluteString");
    NSString *key = nil;
    if ([plain isKindOfClass:NSString.class]) {
        if ([plain length] != 36 || ![plain hasPrefix:@"spotify:track:"]) return nil;
        key = [plain substringFromIndex:14];
    } else {
        // Eevee's SPTURL protocol also exposes a bare track identifier.
        key = field(uri, @"spt_trackIdentifier");
    }
    if (![key isKindOfClass:NSString.class] || key.length != 22) return nil;
    return [key rangeOfString:@"^[A-Za-z0-9]{22}$" options:NSRegularExpressionSearch].location == 0 ? [key copy] : nil;
}

// Take a value snapshot on the observer thread. Player objects are never
// retained across callbacks. SPTPlayerTrack exposes trackTitle and artistName.
static NSString *nameValue(id obj) {
    return [obj isKindOfClass:NSString.class] && [obj length] && [obj length] <= 512 ? [obj copy] : nil;
}

static NSDictionary *metadata(id track, NSNumber *duration) {
    id raw = field(track, @"metadata");
    NSDictionary *meta = [raw isKindOfClass:NSDictionary.class] ? raw : nil;
    NSString *title = nameValue(field(track, @"trackTitle")) ?: nameValue(field(track, @"name")) ?:
                      nameValue(field(track, @"title")) ?: nameValue(meta[@"name"]) ?: nameValue(meta[@"title"]);
    if (!title) return nil;
    NSMutableArray *artists = [NSMutableArray array];
    id list = field(track, @"artists");
    if ([list isKindOfClass:NSArray.class]) {
        for (id artist in list) {
            NSString *name = nameValue(artist) ?: nameValue(field(artist, @"name"));
            if (name) [artists addObject:name];
            if (artists.count >= 16) break;
        }
    }
    NSString *primary = nameValue(field(track, @"artistName")) ?: nameValue(meta[@"artist_name"]) ?:
                        nameValue(field(track, @"artistTitle")) ?: nameValue(field(track, @"artist"));
    if (primary) [artists addObject:primary];
    if (!artists.count) return nil;
    double ms = number(track, @"durationMs").doubleValue;
    if (!ms) {
        double value = (duration ?: number(track, @"duration")).doubleValue;
        ms = value > 10000 ? value : value * 1000;
    }
    if (!isfinite(ms) || ms < 1000 || ms >= 86400000) ms = 0;
    id release = field(track, @"album");
    NSString *album = nameValue(meta[@"album_name"]) ?: nameValue(meta[@"album_title"]) ?:
                      nameValue(field(track, @"albumTitle")) ?: nameValue(field(track, @"albumName")) ?:
                      nameValue(field(release, @"name")) ?: nameValue(field(release, @"title"));
    id uri = meta[@"album_uri"] ?: field(track, @"albumURI") ?: field(release, @"URI") ?: field(release, @"uri");
    NSString *albumID = EACAlbumID([uri isKindOfClass:NSURL.class] ? [uri absoluteString] : nameValue(uri));
    return @{@"title":title, @"artists":[artists copy], @"durationMS":@(ms),
             @"album":album ?: @"", @"albumID":albumID ?: @"",
             @"albumArtist":nameValue(meta[@"album_artist_name"]) ?: primary ?: artists.firstObject};
}

static NSData *decode(NSURL *url, unsigned rate) {
    ExtAudioFileRef file = NULL;
    if (ExtAudioFileOpenURL((__bridge CFURLRef)url, &file)) return nil;
    AudioStreamBasicDescription fmt = {
        .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        .mBytesPerPacket = 4, .mFramesPerPacket = 1, .mBytesPerFrame = 4,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 16
    };
    OSStatus status = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                              sizeof fmt, &fmt);
    NSMutableData *pcm = [NSMutableData data];
    int16_t block[8192];
    while (!status && pcm.length < 64 * 1024 * 1024) {
        AudioBufferList buffers = {1, {{2, sizeof block, block}}};
        UInt32 frames = 4096;
        status = ExtAudioFileRead(file, &frames, &buffers);
        if (status || !frames) break;
        [pcm appendBytes:block length:4 * frames];
    }
    ExtAudioFileDispose(file);
    return status || pcm.length < rate * 4 || pcm.length >= 64 * 1024 * 1024 ? nil : pcm;
}

static dispatch_queue_t work;
static double anchor, stamp;
static BOOL playing;
static EACPhase playerPhase = EACWaiting;
static BOOL catalogFailed, decodeFailed;
static unsigned sampleRate, activeTag;
static EACCatalog *catalog;
static NSDictionary *currentInfo, *upcomingInfo;
static NSMutableSet<NSURL *> *pending;
static NSMutableDictionary<NSURL *, NSNumber *> *failures;
static const uint64_t diskLimit = 256 * 1024 * 1024;
static NSURL *folder;
static NSCache<NSString *, EACDecodedTrack *> *decoded;
static NSURLSession *session;
static void prepare(NSString *key);

static NSURL *lookup(NSString *key, NSDictionary *info) {
    if (!key) return nil;
    return [catalog lookup:key title:info[@"title"] artists:info[@"artists"] durationMS:[info[@"durationMS"] doubleValue]];
}

static void displayMatch(NSString *sid, NSDictionary *info) {
    EACCatalog *index = catalog;
    dispatch_async(dispatch_get_main_queue(), ^{ EACDisplayMatch(index, sid, info); });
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

static void updateLinks(void) {
    NSURL *now = lookup(current, currentInfo);
    NSURL *next = lookup(upcoming, upcomingInfo);
    // Availability is independent of permission to use this source.
    currentAvailable = now != nil;
    if (now && current) displayMatch(current, currentInfo);
    if (next && upcoming && ![current isEqual:upcoming]) displayMatch(upcoming, upcomingInfo);
    if (current && [excludedIDs containsObject:current]) now = nil;
    if (upcoming && [excludedIDs containsObject:upcoming]) next = nil;
    if (currentLink && ![currentLink isEqual:now]) {
        decodeFailed = NO;
        install(nil, 0, 0, activeTag, false, false);
    }
    if (upcomingLink && ![upcomingLink isEqual:next]) {
        while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
        cursor.next = NULL;
        atomic_flag_clear(&busy);
    }
    currentLink = now;
    upcomingLink = next;
    rememberExcluded(current, currentInfo);
    if (![current isEqual:upcoming]) rememberExcluded(upcoming, upcomingInfo);
    for (NSURL *url in failures.allKeys) {
        if (![url isEqual:now] && ![url isEqual:next]) [failures removeObjectForKey:url];
    }
}

static NSURL *source(NSString *key) {
    if (!EACValidTrackKey(key)) return nil;
    return [folder URLByAppendingPathComponent:[key stringByAppendingPathExtension:@"mp3"]];
}

static dispatch_queue_t indexing;
static void request(NSURL *url, NSUInteger limit, dispatch_queue_t queue, void (^done)(NSURL *, BOOL)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    if (queue == indexing) request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSessionDownloadTask *task = [session downloadTaskWithRequest:request completionHandler:
        ^(NSURL *tmp, NSURLResponse *response, NSError *error) {
        NSNumber *size = nil;
        [tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ?
                           [(NSHTTPURLResponse *)response statusCode] : 0;
        BOOL valid = !error && status == 200 &&
                     [response.URL isEqual:url] && size.unsignedLongValue > 0 &&
                     size.unsignedLongValue <= limit;
        BOOL transient = (error && error.code != NSURLErrorCancelled) ||
                         status == 408 || status == 429 || status >= 500;
        dispatch_sync(queue, ^{ done(valid ? tmp : nil, transient); });
    }];
    [task resume];
}

static void prepareSelected(NSURL *url) {
    if (playing && [currentLink isEqual:url]) prepare(current);
    if ([upcomingLink isEqual:url] && ![current isEqual:upcoming]) prepare(upcoming);
}

static BOOL cacheAudio(NSURL *tmp, NSURL *local) {
    NSNumber *size = nil;
    if (!tmp || ![tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size) return NO;
    NSMutableSet *keep = [NSMutableSet set];
    if (currentLink) [keep addObject:source(currentLink.lastPathComponent).lastPathComponent];
    if (upcomingLink) [keep addObject:source(upcomingLink.lastPathComponent).lastPathComponent];
    if (!EACMakeRoom(folder, keep, diskLimit, size.unsignedLongLongValue)) return NO;
    return [NSFileManager.defaultManager moveItemAtURL:tmp toURL:local error:nil];
}

static void prepare(NSString *key) {
    if (atomic_load(&spotifyOnly) || !key || !([current isEqual:key] || [upcoming isEqual:key])) return;
    NSURL *url = [current isEqual:key] ? currentLink : upcomingLink;
    NSURL *local = source(url.lastPathComponent);
    if (!local || !folder) return;
    if (![NSFileManager.defaultManager fileExistsAtPath:local.path]) {
        if ([pending containsObject:local] || failures[url].unsignedIntValue >= 4) return;
        [pending addObject:local];
        request(url, 20 * 1024 * 1024, work, ^(NSURL *tmp, BOOL transient) {
            if (![currentLink isEqual:url] && ![upcomingLink isEqual:url]) {
                [pending removeObject:local];
                return;
            }
            if (!cacheAudio(tmp, local)) {
                unsigned count = transient ? failures[url].unsignedIntValue + 1 : 4;
                failures[url] = @(count);
                unsigned delay = EACRetryDelay(count);
                if (!delay) { [pending removeObject:local]; return; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay * NSEC_PER_SEC), work, ^{
                    [pending removeObject:local];
                    prepareSelected(url);
                });
                return;
            }
            [pending removeObject:local];
            [failures removeObjectForKey:url];
            // Regional Spotify IDs can share one source. Re-check the active
            // selection instead of acting on the queue at download start.
            prepareSelected(url);
        });
        return;
    }
    if (!sampleRate || !playing || atomic_load(&interrupted) ||
        activeOutput != atomic_load(&outputRevision)) return;
    BOOL isCurrent = [key isEqual:current];
    if (!isCurrent && !EACReady() && currentLink) return;
    NSString *cacheKey = [NSString stringWithFormat:@"%@-%u", url.lastPathComponent, sampleRate];
    EACDecodedTrack *track = [decoded objectForKey:cacheKey];
    bool warm = track != nil;
    if (!track) {
        NSData *pcm = decode(local, sampleRate);
        if (!pcm) {
            if (isCurrent) decodeFailed = YES;
            return;
        }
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
        decodeFailed = NO;
        double seconds = anchor + MAX(0, NSProcessInfo.processInfo.systemUptime - stamp);
        BOOL transients = [catalog useTransientSyncForID:key source:url
                                          decodedSeconds:track.pcm.length / (4.0 * sampleRate)];
        install(track, sampleRate, seconds, activeTag, warm, transients);
        // A queue update may have arrived while this track was downloading.
        if (EACReady() && upcoming && ![upcoming isEqual:current])
            dispatch_async(work, ^{ prepare(upcoming); });
    }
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
        request(url, 4000000, indexing, ^(NSURL *tmp, BOOL transient) {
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
        catalogFailed = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ EACDisplayCatalog(index); });
        updateLinks();
        if (playing && !EACReady()) prepare(current);
        if (![current isEqual:upcoming]) prepare(upcoming);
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
                               @"durations":durations, @"albums":albums, @"schema":@4,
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
    NSURL *file = [folder URLByAppendingPathComponent:@"catalog-v2.json"];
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
        double age = NSDate.date.timeIntervalSince1970 - [number(cache, @"updated") doubleValue];
        // Keep the old snapshot usable offline, but fetch album membership on upgrade.
        if ([cache[@"schema"] isEqual:@4] && durations.count && local.pairCount > 1 &&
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
        decodeFailed = NO;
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
    if (playing && sampleRate && !EACReady()) prepare(current);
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
            pending = [NSMutableSet set];
            failures = [NSMutableDictionary dictionary];
            EACMakeRoom(folder, [NSSet set], diskLimit, 0);
            indexing = dispatch_queue_create("com.roylax1337.eac.catalog", DISPATCH_QUEUE_SERIAL);
            NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
            cfg.timeoutIntervalForResource = 35;
            cfg.HTTPMaximumConnectionsPerHost = 2;
            session = [NSURLSession sessionWithConfiguration:cfg];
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
        if (!enabled || atomic_load(&spotifyOnly)) return;
        updateRate();
        if (playing) prepare(current);
        if (![current isEqual:upcoming]) prepare(upcoming);
    });
}

// Apply all changes on the same queue as track switches and downloads.
// Removing unrelated entries must never reset the running audio synchronizer.
static void removeExclusions(NSArray<NSString *> *keys) {
    NSSet *removed = [NSSet setWithArray:keys];
    if (![removed intersectsSet:excludedIDs]) return;
    BOOL refreshCurrent = current && [excludedIDs containsObject:current] && [removed containsObject:current];
    BOOL refreshNext = upcoming && [excludedIDs containsObject:upcoming] && [removed containsObject:upcoming];
    [excludedIDs minusSet:removed];
    [excludedNames removeObjectsForKeys:keys];
    [NSUserDefaults.standardUserDefaults setObject:excludedIDs.allObjects forKey:exclusionsKey];
    [NSUserDefaults.standardUserDefaults setObject:excludedNames forKey:namesKey];
    if (!refreshCurrent && !refreshNext) return;
    updateLinks();
    if (refreshCurrent && playing && !EACReady()) prepare(current);
    if (refreshNext && ![current isEqual:upcoming]) prepare(upcoming);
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
        updateLinks(); // Also drops installed PCM and any queued preview for this ID.
        [NSUserDefaults.standardUserDefaults setObject:excludedIDs.allObjects forKey:exclusionsKey];
        if (![current isEqual:upcoming]) prepare(upcoming);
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
    if (!sampleRate) return EACWaitingAudio;
    if (failures[currentLink].unsignedIntValue >= 4) return EACDownloadFailed;
    if ([pending containsObject:source(currentLink.lastPathComponent)]) return EACDownloading;
    if (activeOutput != atomic_load(&outputRevision)) return EACWaitingAudio;
    if (!EACReady()) return decodeFailed ? EACDecodeFailed : EACWaitingAudio;
    uint64_t stamp = atomic_load(&renderStamp);
    if (!stamp || clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - (stamp & ~UINT64_C(1)) > 500 * NSEC_PER_MSEC)
        return EACWaitingAudio;
    return (stamp & 1) ? EACReplacing : EACSyncing;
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

void EACReadStatus(void (^completion)(EACStatus)) {
    EACReadPlayerStatus(^(EACStatus status, NSString *key, bool excluded, bool available) {
        completion(status);
    });
}

void EACReadPlayerStatus(void (^completion)(EACStatus, NSString *, bool, bool)) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion((EACStatus){0, EACConflict}, nil, false, false); });
        return;
    }
    initialize();
    dispatch_async(work, ^{
        int count = catalog ? (int)catalog.count : (catalogFailed ? -1 : 0);
        EACStatus snapshot = {count, currentPhase()};
        NSString *key = activeTag == atomic_load(&generation) ? current : nil;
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
            completion(visible, key, excluded, available);
        });
    });
}

void EACObserveState(id state) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) return;
    initialize();
    id track = field(state, @"track");
    NSString *key = trackID(track);
    NSNumber *pos = number(state, @"position"), *duration = number(state, @"duration");
    NSDictionary *info = key ? metadata(track, duration) : nil;
    double seconds = pos.doubleValue / (duration.doubleValue > 10000 || pos.doubleValue > 10000 ? 1000 : 1);
    NSNumber *speed = number(state, @"playbackSpeed");
    NSNumber *isPlaying = number(state, @"isPlaying");
    // Pausing can zero the rate before isPlaying changes, or omit position.
    // A reported pause closes the audio gate even if isPlaying is stale.
    BOOL paused = (isPlaying && !isPlaying.boolValue) || (speed && speed.doubleValue == 0) ||
                  number(state, @"isPaused").boolValue;
    BOOL play = !paused && key && isPlaying.boolValue && pos &&
                isfinite(seconds) && seconds >= 0 && seconds < 86400 &&
                (!speed || speed.doubleValue == 1);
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
            if (activeTag != tag) decodeFailed = NO;
            activeTag = tag;
            BOOL switched = ![key isEqual:current];
            if (switched || (info && ![currentInfo isEqual:info])) {
                currentInfo = info ?: ([key isEqual:upcoming] ? upcomingInfo : nil);
                current = key;
                updateLinks();
            }
            playing = play;
            playerPhase = paused ? EACPaused : !key ? EACUnknownTrack :
                          speed && speed.doubleValue != 1 ? EACUnsupported : EACWaiting;
            anchor = seconds;
            stamp = now;
            if (!play) {
                install(nil, 0, 0, tag, false, false);
                return;
            }
            updateRate();
            if (!EACReady()) prepare(current);
        });
    }
}

void EACQueueChanged(id queue) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) return;
    initialize();
    unsigned revision = atomic_fetch_add(&queueRevision, 1) + 1;
    id list = [queue isKindOfClass:NSArray.class] ? queue :
              (field(queue, @"nextTracks") ?: field(queue, @"nextItems") ?: field(queue, @"upcomingTracks"));
    id item = [list isKindOfClass:NSArray.class] ? [list firstObject] : nil;
    id track = field(item, @"track") ?: item;
    NSString *key = trackID(track);
    NSDictionary *info = key ? metadata(track, nil) : nil;
    dispatch_async(work, ^{
        if (revision != atomic_load(&queueRevision)) return;
        upcomingRevision = revision;
        upcoming = key;
        upcomingInfo = info;
        updateLinks();
        if (![current isEqual:key]) prepare(key);
    });
}
