#pragma once
#import <Foundation/Foundation.h>

void EACReadExclusions(void (^ _Nonnull completion)(NSArray<NSDictionary<NSString *, NSString *> *> * _Nonnull rows));
void EACRemoveExclusions(NSArray<NSString *> * _Nonnull keys);
void EACObserveState(id _Nonnull state);
void EACQueueChanged(id _Nonnull queue);

typedef enum {
    EACWaiting, EACUnknownTrack, EACPaused, EACUnsupported, EACMissing,
    EACDownloading, EACDownloadFailed, EACDecodeFailed, EACWaitingAudio,
    EACSyncing, EACReplacing, EACConflict, EACSpotifyOnly, EACExcluded
} EACPhase;

typedef struct {
    int catalogCount; // 0 while loading, -1 if unavailable
    EACPhase phase;
} EACStatus;

typedef enum {
    EACCatalogChecked, EACCatalogPartial, EACCatalogUnavailable
} EACCatalogResult;
typedef void (^EACCatalogCompletion)(EACCatalogResult result);
_Bool EACStatisticsEnabled(void);
void EACSetStatisticsEnabled(_Bool enabled);
void EACReadCatalogSource(void (^ _Nonnull completion)(NSString * _Nonnull summary, NSString * _Nullable host));
void EACRefreshCatalog(EACCatalogCompletion _Nonnull completion);
void EACReadStatus(void (^ _Nonnull completion)(EACStatus status, NSString * _Nullable detail, int signal));
void EACReadCache(void (^ _Nonnull completion)(unsigned limitMB, uint64_t bytes, unsigned tracks));
void EACSetCacheLimit(unsigned limitMB);
void EACStartUI(void);
void EACRowLayout(id _Nonnull row);
void EACRowWillReuse(id _Nonnull row);
void EACListLayout(id _Nonnull list);
_Bool EACReplacementEnabled(void);
void EACSetReplacementEnabled(_Bool enabled);

typedef struct {
    _Bool available, bridge, library, enabled, automatic, wifiOnly, running, currentSaved, keepPlayed, idOnly;
    unsigned checked, total, saved, failed, revision;
} EACOfflineStatus;
typedef enum {
    EACCheckLibrary, EACScanDownloads, EACStopScan, EACSaveCurrent, EACClearSaved,
    EACAutoOn, EACAutoOff, EACWiFiOnly, EACAnyNetwork, EACKeepPlayedOn, EACKeepPlayedOff
} EACOfflineAction;
void EACReadOffline(void (^ _Nonnull completion)(EACOfflineStatus status, NSString * _Nonnull message,
                                                NSString * _Nullable currentID));
void EACReadSavedSize(void (^ _Nonnull completion)(uint64_t bytes, unsigned tracks));
void EACOfflinePerform(EACOfflineAction action, NSString * _Nullable currentID);
