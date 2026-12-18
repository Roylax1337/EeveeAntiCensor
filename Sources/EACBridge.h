#pragma once
void EACObserveState(id _Nonnull state);
void EACQueueChanged(id _Nonnull queue);

typedef enum {
    EACWaiting, EACUnknownTrack, EACPaused, EACUnsupported, EACMissing,
    EACDownloading, EACDownloadFailed, EACDecodeFailed, EACWaitingAudio,
    EACSyncing, EACReplacing, EACConflict, EACSpotifyOnly
} EACPhase;

typedef struct {
    int catalogCount; // 0 while loading, -1 if unavailable
    EACPhase phase;
} EACStatus;

void EACReadStatus(void (^ _Nonnull completion)(EACStatus status));
void EACStartUI(void);
_Bool EACReplacementEnabled(void);
void EACSetReplacementEnabled(_Bool enabled);
