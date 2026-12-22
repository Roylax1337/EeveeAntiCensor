// Run the real coordinator with a deterministic clock, no network and no player.
#import "EACOffline.h"
#import "EACLibrary.h"
#import "EACQueue.h"
#import "EACCatalog.h"
#import <Block.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

static dispatch_block_t jobs[128];
static unsigned head, tail;
static void enqueue(dispatch_queue_t queue, dispatch_block_t job) {
    assert(tail < 128);
#if __has_feature(objc_arc)
    jobs[tail++] = job;
#else
    jobs[tail++] = Block_copy(job);
#endif
}
static void later(dispatch_time_t time, dispatch_queue_t queue, dispatch_block_t job) {
    enqueue(queue, job);
}
static void step(void) {
    assert(head < tail);
    jobs[head++]();
}
static void drain(void) { while (head < tail) step(); }

#define dispatch_async enqueue
#define dispatch_after later
#import "EACOffline.m"
#undef dispatch_after
#undef dispatch_async

static NSString *const first = @"1111111111111111111111";
static NSString *const second = @"2222222222222222222222";
static NSString *const third = @"3333333333333333333333";
static unsigned reads, requests, cancelled;
static BOOL busyPlayer, metadata = YES, enough = YES;
static EACPhase phase;
static NSURL *dir;
static void (^networkChanged)(BOOL);

@interface TestTransfer : NSObject
@end
@implementation TestTransfer
- (void)cancel { ++cancelled; }
@end

BOOL EACLibrarySupported(void) { return YES; }
BOOL EACLibraryHasMetadata(void) { return metadata; }
void EACLibraryRead(void (^completion)(NSArray *)) {
    ++reads;
    completion(@[@"spotify:track:1111111111111111111111", @"spotify:track:1111111111111111111111",
                 @"spotify:track:2222222222222222222222", @"spotify:track:3333333333333333333333"]);
}
void EACLibraryMetadata(NSString *sid, void (^completion)(NSDictionary *, BOOL)) {
    assert([sid isEqual:second] && metadata);
    completion(@{@"title":@"Song", @"artists":@[@"Artist"]}, NO);
}
void EACLibraryCancel(void) {}
void EACLibraryObserve(dispatch_block_t changed) {}
BOOL EACOfflineHasSpace(NSURL *url) { return enough; }
BOOL EACOfflineAudioFile(NSURL *url) { return YES; }
NSURL *EACOfflineDirectory(void) { return dir; }
void EACOfflineWatch(dispatch_queue_t queue, void (^network)(BOOL), dispatch_block_t foreground) {
#if __has_feature(objc_arc)
    networkChanged = network;
#else
    networkChanged = Block_copy(network);
#endif
}
dispatch_queue_t EACOfflineWorker(void) { return dispatch_get_main_queue(); }
EACPhase EACOfflinePlaybackPhase(void) { return phase; }
BOOL EACPlayerDownloading(void) { return busyPlayer; }
_Bool EACReplacementEnabled(void) { return 1; }

static void put(NSURL *file) {
    assert([[@"test" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:file atomically:YES]);
}

NSURLSessionDownloadTask *EACOfflineFetch(NSURL *url, BOOL wifiOnly,
                                         void (^done)(NSURL *, NSString *, EACRecovery)) {
    assert(wifiOnly && !busyPlayer && [url.lastPathComponent isEqual:@"42"]);
    ++requests;
    enqueue(worker, ^{
        NSURL *temp = [cache URLByAppendingPathComponent:@"incoming"];
        put(temp);
        done(temp, nil, EACNoRetry); // Even a cancelled task may reply.
    });
    return (NSURLSessionDownloadTask *)[TestTransfer new];
}

int main(void) {
    @autoreleasepool {
        char path[] = "/tmp/eac-offline-XXXXXX";
        assert(mkdtemp(path));
        NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] isDirectory:YES];
        dir = [root URLByAppendingPathComponent:@"saved" isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        assert([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
        EACOfflineInit(EACOfflineWorker(), root, [NSSet setWithObject:third]);
        state.automatic = NO;
        state.wifiOnly = YES;
        state.keepPlayed = NO;
        NSString *base = @"https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/tracks/";
        NSArray *rows = @[@{@"id":@"41", @"url":[base stringByAppendingString:@"41"], @"t":@"Known", @"a":@[@"Artist"]},
                          @{@"id":@"42", @"url":[base stringByAppendingString:@"42"], @"t":@"Song", @"a":@[@"Artist"]}];
        NSArray *pairs = @[@{@"spotify_id":first, @"yandex_id":@"41", @"status":@"verified_test"}];
        EACOfflineCatalog([[EACCatalog alloc] initWithRows:rows matches:pairs]);
        put(EACAudioPath(cache, @"41", NO));
        start(YES); drain();
        assert(state.library && !state.running && !requests && !EACMeasureCache(saved).tracks);
        start(NO); drain();
        assert(!state.running && reads == 1); // Wi-Fi only.
        networkChanged(YES);
        metadata = NO;
        start(NO); drain();
        assert(state.idOnly && state.total == 2 && state.saved == 1 && !requests);
        metadata = YES;
        start(NO);
        while (!task) step();
        networkChanged(NO);
        drain();
        assert(cancelled == 1 && !state.running && !EACCachedAudio(saved, @"42"));
        networkChanged(YES);
        start(NO);
        while (!task) step();
        busyPlayer = YES;
        EACOfflineYield();
        step(); // stale transfer
        assert(!EACCachedAudio(saved, @"42") && cancelled == 2);
        busyPlayer = NO;
        drain();
        assert(!state.running && state.saved == 1 && state.checked == 2 && requests == 3);
        assert(EACMeasureCache(saved).tracks == 2);
        start(NO); drain();
        assert(!state.saved && requests == 3); // no duplicate transfer

        state.keepPlayed = YES;
        put(EACAudioPath(cache, @"43", NO));
        EACOfflineTrack(second, [NSURL URLWithString:[base stringByAppendingString:@"43"]]);
        phase = EACSyncing;
        EACOfflinePlaybackChanged(YES); step();
        assert(!EACCachedAudio(saved, @"43"));
        EACOfflinePlaybackChanged(NO); // pause before lock
        phase = EACReplacing;
        drain();
        assert(!EACCachedAudio(saved, @"43"));
        enough = NO;
        EACOfflinePlaybackChanged(YES); drain();
        assert(!EACCachedAudio(saved, @"43"));
        enough = YES;
        EACOfflinePlaybackChanged(YES); drain();
        assert(EACCachedAudio(saved, @"43") && requests == 3);
        assert([fm removeItemAtURL:root error:NULL]);
        puts("List check, ID-only, Wi-Fi loss, stale callbacks, queue priority, dedup and synced saves passed");
    }
}
