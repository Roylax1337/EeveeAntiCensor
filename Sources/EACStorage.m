#import "EACStorage.h"

unsigned EACRetryDelay(unsigned failures) {
    static const unsigned delays[] = {0, 2, 8, 30};
    return failures < sizeof delays / sizeof *delays ? delays[failures] : 0;
}

BOOL EACMakeRoom(NSURL *folder, NSSet *protectedNames, uint64_t limit, uint64_t incoming) {
    if (!folder || incoming > limit) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *names = [fm contentsOfDirectoryAtPath:folder.path error:NULL];
    if (!names) return NO;
    NSMutableArray *candidates = [NSMutableArray array];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
    uint64_t total = incoming;
    for (NSString *name in names) {
        NSString *key = name.stringByDeletingPathExtension;
        if (![name.pathExtension isEqual:@"mp3"] || !key.length || key.length > 14 ||
            [key rangeOfCharacterFromSet:invalid].location != NSNotFound) continue;
        NSString *path = [folder.path stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        if (![[attrs objectForKey:NSFileType] isEqual:NSFileTypeRegular]) continue;
        NSNumber *size = [attrs objectForKey:NSFileSize];
        total += size.unsignedLongLongValue;
        if ([protectedNames containsObject:name]) continue;
        [candidates addObject:@{@"path":path, @"size":size,
                                @"used":[attrs objectForKey:NSFileModificationDate] ?: NSDate.distantPast}];
    }
    if (total <= limit) return YES;
    [candidates sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"used" ascending:YES]]];
    for (NSDictionary *file in candidates) {
        if ([fm removeItemAtPath:[file objectForKey:@"path"] error:NULL])
            total -= [[file objectForKey:@"size"] unsignedLongLongValue];
        if (total <= limit) return YES;
    }
    return NO;
}
