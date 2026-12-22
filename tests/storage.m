#import "EACStorage.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

static void testProgress(void) {
    EACMeter meter = {.stamp = 10, .speed = -1};
    EACMeasureSpeed(&meter, 4096, 10.1);
    assert(EACSignal(meter.speed) == 0);
    EACMeasureSpeed(&meter, 65536, 10.5);
    assert(meter.speed == 131072 && EACSignal(meter.speed) == 2);
    // Two consumers can poll within one sample interval.
    EACMeasureSpeed(&meter, 70000, 10.55);
    assert(meter.speed == 131072);
    EACMeasureSpeed(&meter, 327680, 11);
    assert(meter.speed == 524288 && EACSignal(meter.speed) == 3);
    EACMeasureSpeed(&meter, 327680, 11.5);
    assert(meter.speed == 0 && EACSignal(meter.speed) == 1);
    assert(EACSignal(131071) == 1 && EACSignal(524287) == 2);
    assert(EACSignal(1048575) == 3 && EACSignal(1048576) == 4);
    assert(EACSignal(20 * 1024 * 1024) == 4);
    assert([EACProgressText(3, 10, 131072) isEqual:@"30% · 128 КБ/с"]);
    assert([EACProgressText(999, 1000, -1) isEqual:@"99% · …"]);
    assert([EACProgressText(10, 10, 1048576) isEqual:@"100% · 1.0 МБ/с"]);
    assert([EACProgressText(1024, -1, 0) isEqual:@"1 КБ · 0 КБ/с"]);
    assert([EACProgressText(2048, 1024, 1024) isEqual:@"2 КБ · 1 КБ/с"]);
}

static NSHTTPURLResponse *http(NSURL *url, NSInteger status) {
    return [[NSHTTPURLResponse alloc] initWithURL:url statusCode:status HTTPVersion:@"HTTP/1.1"
                                   headerFields:@{@"Content-Length":@"1024"}];
}

static void testRecovery(void) {
    NSURL *url = [NSURL URLWithString:@"https://example.org/tracks/1"];
    NSHTTPURLResponse *ok = http(url, 200);
    EACRecovery action;
    NSUInteger limit = 20 * 1024 * 1024;
    assert(!EACDownloadProblem(url, ok, nil, 1024, limit, &action));
    assert(EACDownloadProblem(url, ok, nil, 0, limit, &action) && action == EACAutoRetry);
    assert(EACDownloadProblem(url, ok, nil, 128, limit, &action) && action == EACAutoRetry);
    assert(EACDownloadProblem(url, ok, nil, limit + 1, limit, &action) && action == EACNoRetry);
    assert(EACDownloadProblem(url, http(url, 404), nil, 10, limit, &action) && action == EACNoRetry);
    assert(EACDownloadProblem(url, http(url, 429), nil, 10, limit, &action) && action == EACAutoRetry);
    assert(EACDownloadProblem(url, http(url, 503), nil, 10, limit, &action) && action == EACAutoRetry);
    NSURL *other = [NSURL URLWithString:@"https://example.org/tracks/2"];
    assert(EACDownloadProblem(other, ok, nil, 1024, limit, &action) && action == EACNoRetry);
    NSError *offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    assert(EACDownloadProblem(url, nil, offline, 0, limit, &action) && action == EACAutoRetry);
    NSError *storage = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotWriteToFile userInfo:nil];
    assert(EACDownloadProblem(url, nil, storage, 0, limit, &action) && action == EACManualRetry);
}

static void testFormats(NSURL *folder) {
    assert(!EACAudioPath(folder, @"../1", YES) && !EACCachedAudio(folder, @"bad"));
    NSURL *legacy = EACAudioPath(folder, @"93556498", NO);
    assert(!EACCachedAudio(folder, @"93556498"));
    const unsigned char header[] = {0, 0, 0, 28, 'f', 't', 'y', 'p', 'i', 's', 'o', '5'};
    NSData *sample = [NSData dataWithBytes:header length:sizeof header];
    assert([sample writeToURL:legacy atomically:YES] && EACIsMP4(legacy));
    NSURL *migrated = EACCachedAudio(folder, @"93556498");
    assert([migrated.lastPathComponent isEqual:@"93556498.m4a"]);
    assert(![NSFileManager.defaultManager fileExistsAtPath:legacy.path]);
    assert([[NSData dataWithContentsOfURL:migrated] isEqual:sample]);
    assert([EACCachedAudio(folder, @"93556498") isEqual:migrated]);
    EACCacheStats stats = EACMeasureCache(folder);
    assert(stats.tracks == 1 && stats.bytes == sizeof header);
    assert(!EACMakeRoom(folder, [NSSet setWithObject:@"93556498.m4a"], 11, 0));
    assert(EACMakeRoom(folder, [NSSet set], 11, 0));
    assert(!EACMeasureCache(folder).tracks);
}

static void testOffline(NSURL *cache) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *saved = [cache URLByAppendingPathComponent:@"Offline" isDirectory:YES];
    assert([fm createDirectoryAtURL:saved withIntermediateDirectories:YES attributes:nil error:NULL]);
    NSData *body = [@"audio" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *file = EACAudioPath(cache, @"42", NO);
    assert([body writeToURL:file atomically:YES]);
    assert(!EACSaveAudio(file, saved, @"../42"));
    assert(!EACSaveAudio(file, nil, @"42"));
    assert([EACLocalAudio(cache, nil, @"42") isEqual:file]);
    assert(EACSaveAudio(file, saved, @"42"));
    assert(!EACCachedAudio(cache, @"42"));
    NSURL *local = EACAudioPath(saved, @"42", NO);
    assert([EACLocalAudio(cache, saved, @"42") isEqual:local]);
    assert([[NSData data] writeToURL:file atomically:YES]);
    assert(!EACSaveAudio(file, saved, @"999"));
    assert([[NSMutableData dataWithLength:100] writeToURL:file atomically:YES]);
    assert(EACSaveAudio(file, saved, @"42"));
    assert([EACLocalAudio(cache, saved, @"42") isEqual:local]);
    assert(EACMakeRoom(cache, nil, 0, 0));
    assert([[NSData dataWithContentsOfURL:local] isEqual:body]);
    assert(EACMeasureCache(saved).tracks == 1 && EACMeasureCache(saved).bytes == body.length);
    NSURL *index = [saved URLByAppendingPathComponent:@"catalog-v2.json"];
    assert([body writeToURL:index atomically:YES]);
    assert([body writeToURL:file atomically:YES]);
    assert(EACMakeRoom(saved, nil, 0, 0));
    assert([fm fileExistsAtPath:index.path] && [EACLocalAudio(cache, saved, @"42") isEqual:file]);
    assert([fm removeItemAtURL:saved error:NULL] && [fm removeItemAtURL:file error:NULL]);
}

static void testLimits(void) {
    assert(EACCacheSizeMB(0) == 256 && EACCacheSizeMB(-1) == 256 && EACCacheSizeMB(8192) == 256);
    for (unsigned mb = 256; mb <= 4096; mb *= 2) assert(EACCacheSizeMB(mb) == mb);
    assert((uint64_t)EACCacheSizeMB(4096) * 1024 * 1024 == UINT64_C(4294967296));
}

int main(void) {
    @autoreleasepool {
        char path[] = "/tmp/eac-test-XXXXXX";
        assert(mkdtemp(path));
        NSURL *folder = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        testLimits();
        testRecovery();
        testFormats(folder);
        testOffline(folder);
        testProgress();
        NSArray *names = @[@"1.mp3", @"2.m4a", @"600000001000021.mp3", @"4.mp3", @"catalog-v2.json", @"other.mp3"];
        unsigned time = 0;
        for (NSString *name in names) {
            NSDate *stamp = [NSDate dateWithTimeIntervalSince1970:++time];
            assert([fm createFileAtPath:[folder.path stringByAppendingPathComponent:name]
                               contents:[NSMutableData dataWithLength:100]
                             attributes:@{NSFileModificationDate:stamp}]);
        }
        assert([EACCachedAudio(folder, @"1").lastPathComponent isEqual:@"1.mp3"]);
        assert(!EACIsMP4(EACCachedAudio(folder, @"1")));
        EACCacheStats stats = EACMeasureCache(folder);
        assert(stats.tracks == 4 && stats.bytes == 400);
        NSSet *keep = [NSSet setWithObjects:@"1.mp3", @"2.m4a", nil];
        assert(EACMakeRoom(folder, keep, 400, 100));
        NSArray *remaining = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
        assert(remaining.count == 5 && ![remaining containsObject:@"600000001000021.mp3"]);
        assert(!EACMakeRoom(folder, keep, 400, 500));
        assert(!EACMakeRoom(folder, keep, 200, 1));
        remaining = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
        assert(remaining.count == 4 && [remaining containsObject:@"1.mp3"] &&
               [remaining containsObject:@"2.m4a"] && [remaining containsObject:@"other.mp3"] &&
               [remaining containsObject:@"catalog-v2.json"]);
        assert([fm removeItemAtURL:folder error:NULL]);
        assert(EACRetryDelay(1)==2 && EACRetryDelay(2)==8 && EACRetryDelay(3)==30 && !EACRetryDelay(4));
        puts("Cache limits, audio migration, protected eviction, metering and retries passed");
    }
}
