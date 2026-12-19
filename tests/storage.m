#import "EACStorage.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    @autoreleasepool {
        char path[] = "/tmp/eac-test-XXXXXX";
        assert(mkdtemp(path));
        NSURL *folder = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSArray *names = @[@"1.mp3", @"2.mp3", @"600000001000021.mp3", @"4.mp3", @"catalog-v2.json", @"other.mp3"];
        unsigned time = 0;
        for (NSString *name in names) {
            NSDate *stamp = [NSDate dateWithTimeIntervalSince1970:++time];
            assert([fm createFileAtPath:[folder.path stringByAppendingPathComponent:name]
                               contents:[NSMutableData dataWithLength:100]
                             attributes:@{NSFileModificationDate:stamp}]);
        }
        NSSet *keep = [NSSet setWithObjects:@"1.mp3", @"2.mp3", nil];
        assert(EACMakeRoom(folder, keep, 400, 100));
        NSArray *remaining = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
        assert(remaining.count == 5 && ![remaining containsObject:@"600000001000021.mp3"]);
        assert(!EACMakeRoom(folder, keep, 400, 500));
        assert(!EACMakeRoom(folder, keep, 200, 1));
        remaining = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
        assert(remaining.count == 4 && [remaining containsObject:@"1.mp3"] &&
               [remaining containsObject:@"2.mp3"] && [remaining containsObject:@"other.mp3"] &&
               [remaining containsObject:@"catalog-v2.json"]);
        assert([fm removeItemAtURL:folder error:NULL]);
        assert(EACRetryDelay(1)==2 && EACRetryDelay(2)==8 && EACRetryDelay(3)==30 && !EACRetryDelay(4));
        puts("Cache eviction, protected tracks, non-audio files and bounded retry schedule passed");
    }
}
