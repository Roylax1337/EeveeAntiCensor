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
