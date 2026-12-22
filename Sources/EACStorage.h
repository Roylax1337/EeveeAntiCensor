#pragma once
#import <Foundation/Foundation.h>

// The community manifest also assigns 15-digit keys to album tracks.
// The catalog, file lookup and eviction must accept exactly the same filenames.
static inline BOOL EACValidTrackKey(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length || key.length > 15) return NO;
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

// Called only on the serial worker for EACNative's private cache.
BOOL EACMakeRoom(NSURL *folder, NSSet *protectedNames, uint64_t limit, uint64_t incoming);
unsigned EACRetryDelay(unsigned failures);

typedef struct { uint64_t bytes; unsigned tracks; } EACCacheStats;
EACCacheStats EACMeasureCache(NSURL *folder);
unsigned EACCacheSizeMB(NSInteger requested);
BOOL EACIsMP4(NSURL *file);
NSURL *EACAudioPath(NSURL *folder, NSString *key, BOOL mp4);
NSURL *EACCachedAudio(NSURL *folder, NSString *key);

typedef struct { int64_t bytes; double stamp, speed; } EACMeter;
void EACMeasureSpeed(EACMeter *meter, int64_t received, double now);
int EACSignal(double bytesPerSecond);
NSString *EACProgressText(int64_t received, int64_t expected, double speed);

typedef NS_ENUM(unsigned, EACRecovery) { EACNoRetry, EACManualRetry, EACAutoRetry };
NSString *EACDownloadProblem(NSURL *url, NSHTTPURLResponse *response, NSError *error,
                             uint64_t bytes, NSUInteger limit, EACRecovery *action);

// Saved audio lives outside the evictable cache. Only promote regular files
// from the EAC cache or a completed EAC transfer, never from Spotify storage.
NSURL *EACLocalAudio(NSURL *cache, NSURL *saved, NSString *key);
BOOL EACSaveAudio(NSURL *source, NSURL *saved, NSString *key);
