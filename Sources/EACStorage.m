#import "EACStorage.h"
#include <stdio.h>
#include <string.h>

unsigned EACRetryDelay(unsigned failures) {
    static const unsigned delays[] = {0, 2, 8, 30};
    return failures < sizeof delays / sizeof *delays ? delays[failures] : 0;
}

unsigned EACCacheSizeMB(NSInteger requested) {
    switch (requested) {
        case 512: case 1024: case 2048: case 4096: return (unsigned)requested;
        default: return 256;
    }
}

BOOL EACIsMP4(NSURL *file) {
    if (!file.isFileURL) return NO;
    FILE *stream = fopen(file.path.fileSystemRepresentation, "rb");
    if (!stream) return NO;
    unsigned char header[12];
    BOOL mp4 = fread(header, 1, sizeof header, stream) == sizeof header && !memcmp(header + 4, "ftyp", 4);
    fclose(stream);
    return mp4;
}

NSURL *EACAudioPath(NSURL *folder, NSString *key, BOOL mp4) {
    if (!EACValidTrackKey(key)) return nil;
    return [folder URLByAppendingPathComponent:[key stringByAppendingPathExtension:mp4 ? @"m4a" : @"mp3"]];
}

NSURL *EACCachedAudio(NSURL *folder, NSString *key) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *mp4 = EACAudioPath(folder, key, YES);
    if (!mp4 || [fm fileExistsAtPath:mp4.path]) return mp4;
    NSURL *legacy = EACAudioPath(folder, key, NO);
    if (![fm fileExistsAtPath:legacy.path]) return nil;
    // Older versions gave all containers the .mp3 suffix. Migrate on first use.
    if (EACIsMP4(legacy) && [fm moveItemAtURL:legacy toURL:mp4 error:NULL]) return mp4;
    return legacy;
}

// Both the player and settings poll the same task. Never count bytes twice.
void EACMeasureSpeed(EACMeter *meter, int64_t received, double now) {
    double elapsed = now - meter->stamp;
    if (elapsed < .25 || received < meter->bytes) return;
    meter->speed = (received - meter->bytes) / elapsed;
    meter->bytes = received;
    meter->stamp = now;
}

int EACSignal(double speed) {
    if (speed < 0) return 0; // No sample yet.
    if (speed < 128 * 1024) return 1;
    if (speed < 512 * 1024) return 2;
    return speed < 1024 * 1024 ? 3 : 4;
}

static NSString *amount(double bytes) {
    return bytes >= 1024 * 1024 ? [NSString stringWithFormat:@"%.1f МБ", bytes / (1024 * 1024)] :
                                  [NSString stringWithFormat:@"%u КБ", (unsigned)(bytes / 1024)];
}

NSString *EACProgressText(int64_t received, int64_t expected, double speed) {
    received = MAX(received, 0);
    NSString *progress = expected > 0 && received <= expected ?
        [NSString stringWithFormat:@"%d%%", (int)(100.0 * received / expected)] : amount(received);
    if (speed < 0) return [progress stringByAppendingString:@" · …"];
    return [NSString stringWithFormat:@"%@ · %@/с", progress, amount(speed)];
}

static BOOL scan(NSURL *folder, EACCacheStats *stats, NSMutableArray *candidates, NSSet *protectedNames) {
    if (!folder) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *names = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
    if (!names) return NO;
    for (NSString *name in names) {
        NSString *key = name.stringByDeletingPathExtension;
        if ((![name.pathExtension isEqual:@"mp3"] && ![name.pathExtension isEqual:@"m4a"]) || !EACValidTrackKey(key)) continue;
        NSString *path = [folder.path stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        if (![[attrs objectForKey:NSFileType] isEqual:NSFileTypeRegular]) continue;
        NSNumber *size = [attrs objectForKey:NSFileSize];
        stats->bytes += size.unsignedLongLongValue;
        ++stats->tracks;
        if (!candidates || [protectedNames containsObject:name]) continue;
        [candidates addObject:@{@"path":path, @"size":size,
                                @"used":[attrs objectForKey:NSFileModificationDate] ?: NSDate.distantPast}];
    }
    return YES;
}

EACCacheStats EACMeasureCache(NSURL *folder) {
    EACCacheStats stats = {0};
    scan(folder, &stats, nil, nil);
    return stats;
}

BOOL EACMakeRoom(NSURL *folder, NSSet *protectedNames, uint64_t limit, uint64_t incoming) {
    if (incoming > limit) return NO;
    NSMutableArray *candidates = [NSMutableArray array];
    EACCacheStats stats = {0};
    if (!scan(folder, &stats, candidates, protectedNames)) return NO;
    uint64_t total = incoming + stats.bytes;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (total <= limit) return YES;
    [candidates sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"used" ascending:YES]]];
    for (NSDictionary *file in candidates) {
        if ([fm removeItemAtPath:[file objectForKey:@"path"] error:NULL])
            total -= [[file objectForKey:@"size"] unsignedLongLongValue];
        if (total <= limit) return YES;
    }
    return NO;
}

NSString *EACDownloadProblem(NSURL *url, NSHTTPURLResponse *response, NSError *error,
                             uint64_t bytes, NSUInteger limit, EACRecovery *action) {
    NSInteger status = response.statusCode;
    EACRecovery recovery = EACNoRetry;
    NSString *problem = nil;
    if (error) {
        recovery = EACAutoRetry;
        switch (error.code) {
            case NSURLErrorUnsupportedURL: case NSURLErrorBadURL:
                problem = @"Некорректный адрес источника";
                recovery = EACNoRetry;
                break;
            case NSURLErrorNotConnectedToInternet: problem = @"Нет подключения к интернету"; break;
            case NSURLErrorTimedOut: problem = @"Сервер не ответил вовремя"; break;
            case NSURLErrorNetworkConnectionLost: problem = @"Соединение прервано"; break;
            case NSURLErrorCannotWriteToFile: case NSURLErrorCannotCreateFile:
                problem = @"Не удалось записать файл на устройство";
                recovery = EACManualRetry;
                break;
            case NSURLErrorCancelled: problem = @"Загрузка отменена"; recovery = EACManualRetry; break;
            default: problem = [NSString stringWithFormat:@"Ошибка загрузки (%ld)", (long)error.code];
        }
    } else if (!response) {
        problem = @"Сервер не ответил";
        recovery = EACAutoRetry;
    } else if (![response.URL isEqual:url]) {
        problem = @"Источник перенаправил запрос";
    } else if (status != 200) {
        problem = status == 404 ? @"Файл не найден на сервере (404)" :
                  [NSString stringWithFormat:@"Ошибка сервера (HTTP %ld)", (long)status];
        if (status == 408 || status == 429 || status >= 500) recovery = EACAutoRetry;
    } else if (bytes > limit) {
        problem = [NSString stringWithFormat:@"Файл больше %lu МБ", (unsigned long)(limit / (1024 * 1024))];
    } else if (!bytes) {
        problem = @"Получен пустой файл";
        recovery = EACAutoRetry;
    } else if (response.expectedContentLength > 0 && ![response.allHeaderFields objectForKey:@"Content-Encoding"] &&
               bytes < (uint64_t)response.expectedContentLength) {
        problem = @"Файл загружен не полностью";
        recovery = EACAutoRetry;
    }
    *action = recovery;
    return problem;
}

NSURL *EACLocalAudio(NSURL *cache, NSURL *saved, NSString *key) {
    return EACCachedAudio(saved, key) ?: EACCachedAudio(cache, key);
}

BOOL EACSaveAudio(NSURL *source, NSURL *saved, NSString *key) {
    if (!saved.isFileURL || !source.isFileURL || !EACValidTrackKey(key)) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:source.path error:NULL];
    if (![[attrs objectForKey:NSFileType] isEqual:NSFileTypeRegular] ||
        ![[attrs objectForKey:NSFileSize] unsignedLongLongValue]) return NO;
    if (EACCachedAudio(saved, key)) return YES;
    NSURL *target = EACAudioPath(saved, key, EACIsMP4(source));
    return [fm moveItemAtURL:source toURL:target error:NULL];
}
