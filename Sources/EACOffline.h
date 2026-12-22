#pragma once
#import "EACBridge.h"
#import "EACStorage.h"
#import <dispatch/dispatch.h>
@class NSURLSessionDownloadTask;
@class EACCatalog;

// Private API. All operations run on the serial EAC worker, outside render.
void EACOfflineInit(dispatch_queue_t queue, NSURL *cache, NSSet *exclusions);
NSURL *EACSavedDirectory(void);
NSURL *EACSavedIndex(void);
void EACOfflineCatalog(EACCatalog *index);
void EACOfflineYield(void);
void EACOfflineInvalidated(void);
void EACOfflineTrack(NSString *sid, NSURL *url);
void EACOfflineExcluded(NSString *sid);
void EACOfflineMode(BOOL enabled);
void EACOfflinePlaybackChanged(BOOL installed);
EACPhase EACOfflinePlaybackPhase(void);

// Network ownership stays in EACNative. The library uses the same source
// policy and validation but never consumes a player/queue transfer slot.
dispatch_queue_t EACOfflineWorker(void);
BOOL EACPlayerDownloading(void);
NSURLSessionDownloadTask *EACOfflineFetch(NSURL *url, BOOL wifiOnly,
                                         void (^done)(NSURL *, NSString *, EACRecovery));

// Device services are separate so the same coordinator can be exercised
// with synthetic network changes and temporary files on a build host.
NSURL *EACOfflineDirectory(void);
BOOL EACOfflineHasSpace(NSURL *dir);
BOOL EACOfflineAudioFile(NSURL *file);
void EACOfflineWatch(dispatch_queue_t queue, void (^network)(BOOL), dispatch_block_t foreground);
