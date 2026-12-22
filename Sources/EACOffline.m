#import "EACOffline.h"
#import "EACCatalog.h"
#import "EACLibrary.h"
#import "EACQueue.h"
static NSString *const playedKey = @"EACOfflineKeepPlayed";
static NSString *const autoKey = @"EACOfflineAutomatic";
static NSString *const cellularKey = @"EACOfflineAllowCellular";

// One job, serial with playback selection. The epoch covers library replies,
// delayed wakeups and downloads, including callbacks arriving after cancellation.
static dispatch_queue_t worker;
static NSURL *cache, *saved;
static NSSet *excluded;
static EACCatalog *catalog;
static NSString *current, *currentKey, *message;
static EACOfflineStatus state;
static NSArray<NSString *> *ids;
static NSMutableSet *sources;
static NSURLSessionDownloadTask *task;
static NSUInteger epoch, schedule, playbackRevision;
static unsigned consecutiveErrors, metadataErrors;
static BOOL repeatScan, wifi, networkKnown;
static double lastRead;

NSURL *EACSavedDirectory(void) { return state.available ? saved : nil; }
// The catalog queue can use this immutable URL even during an audio clear.
NSURL *EACSavedIndex(void) { return [saved URLByAppendingPathComponent:@"catalog-v2.json"]; }
void EACOfflineInvalidated(void) { ++state.revision; }

void EACOfflineTrack(NSString *sid, NSURL *url) {
    if (![current isEqual:sid] || ![currentKey isEqual:url.lastPathComponent]) ++playbackRevision;
    current = sid;
    currentKey = url.lastPathComponent;
}

static void start(BOOL checkOnly);
static void next(void);

static void cancelRequest(void) {
    ++epoch;
    [task cancel];
    task = nil;
    dispatch_async(dispatch_get_main_queue(), ^{ EACLibraryCancel(); });
}

static void stop(NSString *reason) {
    ++schedule;
    cancelRequest();
    repeatScan = NO;
    state.running = NO;
    ids = nil;
    sources = nil;
    message = reason;
}

static void automaticScan(BOOL changed) {
    if (!state.automatic || !state.enabled || !catalog || !saved) return;
    if (state.running) {
        if (changed) repeatScan = YES;
        return;
    }
    if (!changed && lastRead && NSProcessInfo.processInfo.systemUptime - lastRead < 900) return;
    NSUInteger token = ++schedule;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), worker, ^{
        if (token == schedule && !state.running && state.automatic) start(NO);
    });
}

void EACOfflineCatalog(EACCatalog *index) {
    catalog = index;
    // The next resolution always uses the latest catalog. Do not commit
    // results of a stale match after a catalog replacement.
    if (task) EACOfflineYield();
    automaticScan(NO);
}

void EACOfflineMode(BOOL enabled) {
    state.enabled = enabled;
    if (!enabled) stop(@"Автоподмена выключена");
    else {
        message = nil;
        automaticScan(YES);
    }
}

static void advance(void) {
    ++state.checked;
    NSUInteger token = ++epoch;
    dispatch_async(worker, ^{ if (token == epoch) next(); });
}

void EACOfflineExcluded(NSString *sid) {
    if (!state.running || state.checked >= ids.count || ![[ids objectAtIndex:state.checked] isEqual:sid]) return;
    cancelRequest();
    advance();
}

static void deferTrack(void) {
    NSUInteger token = ++epoch;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), worker, ^{
        if (token == epoch) next();
    });
}

void EACOfflineYield(void) {
    if (!task) return;
    cancelRequest();
    deferTrack();
}

static BOOL saveFile(NSURL *file, NSString *key) {
    if (!file.isFileURL || !state.available) return NO;
    if (!EACOfflineAudioFile(file)) return NO;
    if (!EACSaveAudio(file, saved, key)) return NO;
    ++state.revision;
    return YES;
}

// Triggered by PCM installation, including after a seek or route change.
// A prefetch or a failed sync never qualifies. No IO in the render callback.
static void waitForReplacement(NSUInteger revision) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), worker, ^{
        if (revision != playbackRevision || !state.keepPlayed || !state.enabled || !state.available ||
            [excluded containsObject:current]) return;
        EACPhase phase = EACOfflinePlaybackPhase();
        if (phase == EACWaitingAudio || phase == EACSyncing) {
            waitForReplacement(revision);
            return;
        }
        if (phase != EACReplacing || EACCachedAudio(saved, currentKey)) return;
        NSURL *file = EACCachedAudio(cache, currentKey);
        if (!file) return;
        if (!EACOfflineHasSpace(saved)) {
            if (!state.running) message = @"Мало места для автосохранения";
            return;
        }
        if (!saveFile(file, currentKey) && !state.running) message = @"Не удалось сохранить текущую замену";
    });
}

void EACOfflinePlaybackChanged(BOOL installed) {
    NSUInteger revision = ++playbackRevision;
    if (installed && state.keepPlayed && state.enabled && state.available && current && currentKey)
        waitForReplacement(revision);
}

static void useSource(NSURL *url) {
    NSString *key = url.lastPathComponent;
    if (!EACValidTrackKey(key) || [sources containsObject:key] || EACCachedAudio(saved, key)) {
        advance();
        return;
    }
    if (EACPlayerDownloading()) {
        deferTrack();
        return;
    }
    NSURL *local = EACCachedAudio(cache, key);
    if (local) {
        if (saveFile(local, key)) ++state.saved;
        else ++state.failed;
        [sources addObject:key];
        advance();
        return;
    }
    if (!EACOfflineHasSpace(saved)) {
        stop(@"Недостаточно места. Оставляем свободными 512 МБ");
        return;
    }
    NSUInteger token = ++epoch;
    task = EACOfflineFetch(url, state.wifiOnly, ^(NSURL *file, NSString *problem, EACRecovery recovery) {
        if (token != epoch) return;
        task = nil;
        if (!EACReplacementEnabled() || [excluded containsObject:[ids objectAtIndex:state.checked]]) {
            advance();
            return;
        }
        [sources addObject:key];
        if (!problem && saveFile(file, key)) {
            ++state.saved;
            consecutiveErrors = 0;
        } else {
            ++state.failed;
            if (++consecutiveErrors >= 3) {
                stop(problem ?: @"Не удалось сохранить аудио");
                return;
            }
        }
        advance();
    });
}

static void next(void) {
    if (!state.running) return;
    if (state.checked >= state.total) {
        BOOL again = repeatScan;
        stop(state.total ? @"Проверка завершена" : @"Скачанных треков для проверки нет");
        if (again) automaticScan(YES);
        return;
    }
    NSString *sid = [ids objectAtIndex:state.checked];
    if ([excluded containsObject:sid]) { advance(); return; }
    if (EACPlayerDownloading()) { deferTrack(); return; }
    NSURL *direct = [catalog lookup:sid title:nil artists:nil];
    if (direct) { useSource(direct); return; }
    // A companion without metadata support can still supply exact IDs.
    if (state.idOnly) { advance(); return; }
    NSUInteger token = ++epoch;
    dispatch_async(dispatch_get_main_queue(), ^{
        EACLibraryMetadata(sid, ^(NSDictionary *info, BOOL unavailable) {
            dispatch_async(worker, ^{
                if (token != epoch) return;
                metadataErrors = unavailable ? metadataErrors + 1 : 0;
                if (unavailable) ++state.failed;
                if (metadataErrors >= 3) state.idOnly = YES;
                useSource([catalog lookup:sid title:[info objectForKey:@"title"] artists:[info objectForKey:@"artists"]]);
            });
        });
    });
}

static void start(BOOL checkOnly) {
    if (state.running || !state.available || !state.bridge || (!state.enabled && !checkOnly)) return;
    if (!checkOnly && !catalog) { message = @"Дождитесь загрузки каталога"; return; }
    if (!checkOnly && state.wifiOnly && !wifi) { message = @"Для загрузки нужен Wi-Fi"; return; }
    ++schedule;
    state.running = YES;
    state.total = state.checked = state.saved = state.failed = 0;
    metadataErrors = consecutiveErrors = 0;
    state.idOnly = !EACLibraryHasMetadata();
    message = @"Чтение списка загрузок…";
    NSUInteger token = ++epoch;
    NSSet *skip = checkOnly ? nil : [excluded copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        EACLibraryRead(^(NSArray *uris) {
            // Validate and deduplicate large libraries off both the main
            // thread and the player. next() rechecks live exclusions.
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSArray *snapshot = EACDownloadedIDs(uris, skip);
                dispatch_async(worker, ^{
                    if (token != epoch) return;
                    state.library = snapshot != nil;
                    if (!snapshot) { stop(@"Нет доступа к списку Pixie. Можно повторить позже"); return; }
                    if (checkOnly) {
                        stop([NSString stringWithFormat:@"Pixie · скачанных треков %lu", (unsigned long)snapshot.count]);
                        return;
                    }
                    ids = snapshot;
                    lastRead = NSProcessInfo.processInfo.systemUptime;
                    state.total = (unsigned)ids.count;
                    sources = [NSMutableSet set];
                    message = @"Проверка скачанных треков";
                    next();
                });
            });
        });
    });
}

void EACOfflineInit(dispatch_queue_t queue, NSURL *folder, NSSet *exclusions) {
    worker = queue;
    cache = folder;
    excluded = exclusions;
    saved = EACOfflineDirectory();
    if (!saved) return;
    state.available = YES;
    state.enabled = EACReplacementEnabled();
    state.bridge = EACLibrarySupported();
    state.automatic = state.bridge && [NSUserDefaults.standardUserDefaults boolForKey:autoKey];
    state.keepPlayed = [NSUserDefaults.standardUserDefaults boolForKey:playedKey];
    state.idOnly = !EACLibraryHasMetadata();
    state.wifiOnly = ![NSUserDefaults.standardUserDefaults boolForKey:cellularKey];
    EACOfflineWatch(worker, ^(BOOL connected) {
        if (networkKnown && connected == wifi) return;
        networkKnown = YES;
        wifi = connected;
        if (!state.wifiOnly) return;
        if (!wifi && state.running) stop(@"Wi-Fi отключён. Сохранённые файлы остались на устройстве");
        if (wifi) automaticScan(YES);
    }, ^{ automaticScan(NO); });
    dispatch_async(dispatch_get_main_queue(), ^{
        EACLibraryObserve(^{ dispatch_async(worker, ^{ automaticScan(YES); }); });
    });
}

void EACReadOffline(void (^completion)(EACOfflineStatus, NSString *, NSString *)) {
    dispatch_async(EACOfflineWorker(), ^{
        EACOfflineStatus snapshot = state;
        NSString *label = !saved ? @"Хранилище недоступно" : message ?: @"Готово";
        NSString *sid = nil;
        if (state.available && state.enabled && !state.running && currentKey) {
            snapshot.currentSaved = EACCachedAudio(saved, currentKey) != nil;
            if (!snapshot.currentSaved && EACCachedAudio(cache, currentKey)) sid = current;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(snapshot, label, sid); });
    });
}

void EACReadSavedSize(void (^completion)(uint64_t, unsigned)) {
    dispatch_async(EACOfflineWorker(), ^{
        NSURL *dir = saved;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            EACCacheStats stats = EACMeasureCache(dir);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(stats.bytes, stats.tracks); });
        });
    });
}

void EACOfflinePerform(EACOfflineAction action, NSString *sid) {
    dispatch_async(EACOfflineWorker(), ^{
        if (!state.available) return;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        switch (action) {
            case EACCheckLibrary: start(YES); break;
            case EACScanDownloads: start(NO); break;
            case EACStopScan: stop(@"Остановлено"); break;
            case EACSaveCurrent:
                if (state.running || !state.enabled || ![current isEqual:sid] || !currentKey) return;
                message = saveFile(EACCachedAudio(cache, currentKey), currentKey)
                          ? @"Замена сохранена" : @"Не удалось сохранить текущую замену";
                break;
            case EACKeepPlayedOn:
            case EACKeepPlayedOff:
                state.keepPlayed = action == EACKeepPlayedOn;
                [defaults setBool:state.keepPlayed forKey:playedKey];
                EACOfflinePlaybackChanged(YES);
                break;
            case EACClearSaved:
                stop(nil);
                ++playbackRevision;
                state.keepPlayed = NO;
                [defaults setBool:NO forKey:playedKey];
                state.automatic = NO;
                [defaults setBool:NO forKey:autoKey];
                state.total = state.checked = state.saved = state.failed = 0;
                // Hide the directory from playback until the sweep finishes.
                // EACMakeRoom only removes regular, numeric EAC audio files.
                state.available = NO;
                message = @"Удаление сохранённых замен…";
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    BOOL cleared = EACMakeRoom(saved, [NSSet set], 0, 0);
                    dispatch_async(worker, ^{
                        state.available = YES;
                        ++state.revision;
                        message = cleared ? @"Сохранённые замены удалены" : @"Не все файлы удалось удалить";
                    });
                });
                break;
            case EACAutoOn:
            case EACAutoOff:
                state.automatic = action == EACAutoOn;
                [defaults setBool:state.automatic forKey:autoKey];
                if (state.automatic) automaticScan(YES);
                else stop(@"Автосохранение выключено");
                break;
            case EACWiFiOnly:
            case EACAnyNetwork:
                state.wifiOnly = action == EACWiFiOnly;
                [defaults setBool:!state.wifiOnly forKey:cellularKey];
                if (state.running) stop(@"Сеть изменена. Повторите загрузку");
                automaticScan(YES);
                break;
        }
    });
}
