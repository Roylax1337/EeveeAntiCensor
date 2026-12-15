#import "EACNative.h"
#import "EACSync.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <stdatomic.h>
#import <math.h>

// The audio callback never waits or touches Objective-C objects. Only the
// serial worker installs or releases PCM. It can wait for an in-flight render.
static atomic_flag busy = ATOMIC_FLAG_INIT;
static atomic_bool ready;
static atomic_uint generation;
static atomic_uint queueRevision;
static unsigned upcomingRevision;
static unsigned installed;
static NSData *owner, *preview;
static EACSync cursor;

bool EACReady(void) { return atomic_load(&ready); }

bool EACRender(float **lanes, unsigned channels, unsigned frames, double rate) {
    if (!EACReady() || channels != 2 || atomic_flag_test_and_set(&busy)) return false;
    if (cursor.revision != atomic_load(&queueRevision)) cursor.next = NULL;
    bool ok = installed == atomic_load(&generation) && rate == cursor.rate &&
              EACReplace(&cursor, lanes[0], lanes[1], frames);
    atomic_flag_clear(&busy);
    return ok;
}

static void install(NSData *pcm, unsigned rate, double seconds, unsigned tag, bool warm) {
    if (tag != atomic_load(&generation)) return;
    atomic_store(&ready, false);
    while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
    owner = pcm;
    preview = nil;
    cursor = (EACSync){.pcm = owner.bytes, .length = owner.length / 4,
                       .cursor = llround(seconds * rate), .rate = rate, .warmStart = warm};
    installed = tag;
    atomic_flag_clear(&busy);
    atomic_store(&ready, pcm != nil && tag == atomic_load(&generation));
}

static void stagePreview(NSData *pcm, unsigned rate, unsigned tag, unsigned revision) {
    // Keep at most 250 ms alive independently of NSCache eviction.
    NSUInteger start = 4 * EACLeadingSilence(pcm.bytes, pcm.length / 4, rate);
    NSData *prefix = [pcm subdataWithRange:NSMakeRange(start, MIN(pcm.length - start, rate))];
    while (atomic_flag_test_and_set(&busy)) [NSThread sleepForTimeInterval:.001];
    if (tag == installed && tag == atomic_load(&generation) && rate == cursor.rate &&
        revision == atomic_load(&queueRevision) && cursor.cursor < cursor.length) {
        preview = prefix;
        cursor.next = preview.bytes;
        cursor.nextFrames = (unsigned)(preview.length / 4);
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
    if ([number(obj, @"isAd") boolValue] || [number(obj, @"isPodcast") boolValue]) return nil;
    id uri = field(obj, @"URI") ?: field(obj, @"uri");
    if ([uri isKindOfClass:NSURL.class]) uri = [uri absoluteString];
    if (![uri isKindOfClass:NSString.class] || [uri length] != 36 ||
        ![uri hasPrefix:@"spotify:track:"]) return nil;
    NSString *key = [uri substringFromIndex:14];
    return [key rangeOfString:@"^[A-Za-z0-9]{22}$" options:NSRegularExpressionSearch].location == 0 ? key : nil;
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
static NSString *current, *upcoming;
static double anchor, stamp;
static BOOL playing;
static unsigned sampleRate, activeTag;
static NSMutableDictionary<NSString *, NSURL *> *catalog;
static NSMutableSet<NSString *> *pending;
static NSURL *folder;
static NSCache<NSString *, NSData *> *decoded;
static NSURLSession *session;
static void prepare(NSString *key);

static NSURL *source(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length || key.length > 14 ||
        [key rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return nil;
    return [folder URLByAppendingPathComponent:[key stringByAppendingPathExtension:@"mp3"]];
}

static void request(NSURL *url, NSUInteger limit, void (^done)(NSURL *)) {
    NSURLSessionDownloadTask *task = [session downloadTaskWithURL:url completionHandler:
        ^(NSURL *tmp, NSURLResponse *response, NSError *error) {
        NSNumber *size = nil;
        [tmp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        BOOL valid = !error && [response isKindOfClass:NSHTTPURLResponse.class] &&
                     [(NSHTTPURLResponse *)response statusCode] == 200 &&
                     [response.URL isEqual:url] && size.unsignedLongValue > 0 &&
                     size.unsignedLongValue <= limit;
        dispatch_sync(work, ^{ done(valid ? tmp : nil); });
    }];
    [task resume];
}

static void prepare(NSString *key) {
    if (!key || !([current isEqual:key] || [upcoming isEqual:key])) return;
    NSURL *url = catalog[key];
    NSURL *local = source(url.lastPathComponent);
    if (!local || !folder) return;
    if (![NSFileManager.defaultManager fileExistsAtPath:local.path]) {
        if ([pending containsObject:key]) return;
        [pending addObject:key];
        request(url, 20 * 1024 * 1024, ^(NSURL *tmp) {
            [pending removeObject:key];
            if (tmp && [NSFileManager.defaultManager moveItemAtURL:tmp toURL:local error:nil])
                prepare(key);
        });
        return;
    }
    if (!sampleRate || !playing) return;
    BOOL isCurrent = [key isEqual:current];
    if (!isCurrent && !EACReady() && catalog[current]) return;
    NSString *cacheKey = [NSString stringWithFormat:@"%@-%u", key, sampleRate];
    NSData *pcm = [decoded objectForKey:cacheKey];
    bool warm = pcm != nil;
    if (!pcm) {
        pcm = decode(local, sampleRate);
        if (!pcm) return;
        [decoded setObject:pcm forKey:cacheKey cost:pcm.length];
    }
    if (!isCurrent && EACReady()) {
        stagePreview(pcm, sampleRate, activeTag, upcomingRevision);
    } else if (isCurrent && !EACReady() && activeTag == atomic_load(&generation)) {
        double seconds = anchor + MAX(0, NSProcessInfo.processInfo.systemUptime - stamp);
        install(pcm, sampleRate, seconds, activeTag, warm);
        // A queue update may have arrived while this track was downloading.
        if (EACReady() && upcoming && ![upcoming isEqual:current])
            dispatch_async(work, ^{ prepare(upcoming); });
    }
}

static NSArray *rows(NSURL *url, NSString *name) {
    NSURL *cached = [folder URLByAppendingPathComponent:name];
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    id list = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([list isKindOfClass:NSArray.class] && [list count]) {
        [data writeToURL:cached atomically:YES];
        return list;
    }
    data = [NSData dataWithContentsOfURL:cached];
    list = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [list isKindOfClass:NSArray.class] ? list : @[];
}

static void loadCatalog(void) {
    NSString *base = @"https://raw.githubusercontent.com/Kochan29k/spotify-anticensor-addons/refs/heads/main/data/";
    request([NSURL URLWithString:[base stringByAppendingString:@"merged.json"]], 4000000, ^(NSURL *tmp) {
        NSMutableDictionary *links = [NSMutableDictionary dictionary];
        for (NSDictionary *row in rows(tmp, @"merged.json")) {
            if (![row isKindOfClass:NSDictionary.class]) continue;
            NSString *key = row[@"id"], *link = row[@"url"];
            if (!source(key) || ![link isKindOfClass:NSString.class]) continue;
            NSString *pattern = @"^https://raw[.]githubusercontent[.]com/(Hazzz895/FckCensorData|fcensor-data/FkCensorData_[0-9]+)/refs/heads/main/tracks/[0-9]+$";
            if ([link rangeOfString:pattern options:NSRegularExpressionSearch].location != 0 ||
                ![link.lastPathComponent isEqual:key]) continue;
            links[key] = [NSURL URLWithString:link];
        }
        // Direct pair confirmed for the user's track. No fuzzy title matches.
        if (links[@"119296544"]) catalog[@"4urwKQrRumxyl1uhkmHJsI"] = links[@"119296544"];
        prepare(current);
        prepare(upcoming);
        request([NSURL URLWithString:[base stringByAppendingString:@"spotify-matches.json"]], 1000000, ^(NSURL *file) {
            for (NSDictionary *row in rows(file, @"spotify-matches.json")) {
                if (![row isKindOfClass:NSDictionary.class]) continue;
                NSString *sid = row[@"spotify_id"], *status = row[@"status"];
                if (![sid isKindOfClass:NSString.class] || sid.length != 22 ||
                    ![status isKindOfClass:NSString.class] || ![status hasPrefix:@"verified_"] ||
                    ![row[@"yandex_id"] isKindOfClass:NSString.class]) continue;
                NSURL *link = links[row[@"yandex_id"]];
                if (link && !catalog[sid]) catalog[sid] = link;
            }
            prepare(current);
            prepare(upcoming);
        });
    });
}

static void updateRate(void) {
    double rate = AVAudioSession.sharedInstance.sampleRate;
    sampleRate = rate == 48000 || rate == 44100 ? (unsigned)rate : 0;
}

static void initialize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        work = dispatch_queue_create("com.roylax1337.eac.native", DISPATCH_QUEUE_SERIAL);
        dispatch_async(work, ^{
            NSFileManager *fm = NSFileManager.defaultManager;
            folder = [[fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject
                      URLByAppendingPathComponent:@"EACNative" isDirectory:YES];
            if (!folder || ![fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]) return;
            decoded = [NSCache new];
            decoded.countLimit = 2;
            decoded.totalCostLimit = 80 * 1024 * 1024;
            pending = [NSMutableSet set];
            catalog = [NSMutableDictionary dictionary];
            NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
            cfg.timeoutIntervalForResource = 35;
            cfg.HTTPMaximumConnectionsPerHost = 2;
            session = [NSURLSession sessionWithConfiguration:cfg];
            updateRate();
            loadCatalog();
            [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil
                usingBlock:^(NSNotification *note) {
                    // A route change must not discard a queued track change.
                    // Apply both on the same worker, in observer order.
                    @synchronized (work) {
                        unsigned tag = atomic_load(&generation);
                        atomic_store(&ready, false);
                        dispatch_async(work, ^{
                            if (tag != atomic_load(&generation)) return;
                            install(nil, 0, 0, tag, false);
                            updateRate();
                            if (playing) prepare(current);
                        });
                    }
                }];
        });
    });
}

void EACObserveState(id state) {
    if (NSClassFromString(@"EACProbe") || NSClassFromString(@"EACLoadIndicator")) return;
    initialize();
    NSString *key = trackID(field(state, @"track"));
    NSNumber *pos = number(state, @"position"), *duration = number(state, @"duration");
    double seconds = pos.doubleValue / (duration.doubleValue > 10000 || pos.doubleValue > 10000 ? 1000 : 1);
    NSNumber *speed = number(state, @"playbackSpeed");
    BOOL play = key && [number(state, @"isPlaying") boolValue] && pos &&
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
            current = key;
            activeTag = tag;
            playing = play;
            anchor = seconds;
            stamp = now;
            if (!play) {
                install(nil, 0, 0, tag, false);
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
    id list = [queue isKindOfClass:NSArray.class] ? queue : field(queue, @"nextTracks");
    id item = [list isKindOfClass:NSArray.class] ? [list firstObject] : nil;
    NSString *key = trackID(field(item, @"track") ?: item);
    dispatch_async(work, ^{
        if (revision != atomic_load(&queueRevision)) return;
        upcomingRevision = revision;
        upcoming = key;
        if (![current isEqual:key]) prepare(key);
    });
}
