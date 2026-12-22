#pragma once
#import "EACBridge.h"
#import "EACStorage.h"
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

// Network ownership stays in EACNative. The library uses the same source
// policy and validation but never consumes a player/queue transfer slot.
dispatch_queue_t EACOfflineWorker(void);
BOOL EACPlayerDownloading(void);
NSURLSessionDownloadTask *EACOfflineFetch(NSURL *url, BOOL wifiOnly,
                                         void (^done)(NSURL *, NSString *, EACRecovery));
