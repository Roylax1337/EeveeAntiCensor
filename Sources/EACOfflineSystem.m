#import "EACOffline.h"
#import <AudioToolbox/AudioToolbox.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>

BOOL EACOfflineHasSpace(NSURL *dir) {
    NSNumber *free = nil;
    [dir getResourceValue:&free forKey:NSURLVolumeAvailableCapacityKey error:nil];
    return free && free.unsignedLongLongValue >= 532ULL * 1024 * 1024;
}

BOOL EACOfflineAudioFile(NSURL *file) {
    // Reject HTML and other non-audio responses, including HTTP 200 errors.
    // Fragmented MP4 may lack a packet count until decoded by AVFoundation.
    if (!EACIsMP4(file)) {
        AudioFileID audio = NULL;
        if (AudioFileOpenURL((__bridge CFURLRef)file, kAudioFileReadPermission, 0, &audio)) return NO;
        AudioFileClose(audio);
    }
    return YES;
}

NSURL *EACOfflineDirectory(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *root = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [root URLByAppendingPathComponent:@"EACOffline" isDirectory:YES];
    NSDictionary *attrs = @{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication};
    if (!dir || ![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:attrs error:nil] ||
        ![dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) return nil;
    return dir;
}

void EACOfflineWatch(dispatch_queue_t queue, void (^network)(BOOL), dispatch_block_t foreground) {
    static nw_path_monitor_t monitor;
    monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, queue);
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        BOOL connected = nw_path_get_status(path) == nw_path_status_satisfied &&
                         nw_path_uses_interface_type(path, nw_interface_type_wifi) && !nw_path_is_expensive(path);
        network(connected);
    });
    nw_path_monitor_start(monitor);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            dispatch_async(queue, foreground);
        }];
}
