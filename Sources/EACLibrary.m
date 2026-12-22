#import "EACLibrary.h"
#if !defined(EAC_LIBRARY_BRIDGE) && __has_include("EACCapabilities.h")
#import "EACCapabilities.h"
#endif
#ifndef EAC_LIBRARY_METADATA
#define EAC_LIBRARY_METADATA EAC_LIBRARY_BRIDGE
#endif
#if EAC_LIBRARY_BRIDGE
#import "Tweak.h"
#endif

// The only dependency on Eevee's optional downloads interface. Do not load a
// companion, resolve private symbols or toggle Eevee's own lyrics observers.
static dispatch_block_t cancelRead;
static NSUInteger requestID;

BOOL EACLibrarySupported(void) {
#if EAC_LIBRARY_BRIDGE
    return YES;
#else
    return NO;
#endif
}

BOOL EACLibraryHasMetadata(void) {
#if EAC_LIBRARY_BRIDGE && EAC_LIBRARY_METADATA
    return YES;
#else
    return NO;
#endif
}

void EACLibraryCancel(void) {
    ++requestID;
    dispatch_block_t cancel = cancelRead;
    cancelRead = nil;
    if (cancel) cancel();
}

void EACLibraryObserve(dispatch_block_t changed) {
#if EAC_LIBRARY_BRIDGE
    [NSNotificationCenter.defaultCenter addObserverForName:@"EeveeOfflineAudioTrackDownloaded"
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { changed(); }];
#endif
}

// Do not query the settings factory. Its first result is cached by Eevee,
// while the typed read APIs can discover a companion that loaded later.
void EACLibraryRead(void (^completion)(NSArray *)) {
    EACLibraryCancel();
#if EAC_LIBRARY_BRIDGE
    NSUInteger token = requestID;
    cancelRead = EeveePixieReadDownloadedTrackURIs(^(NSArray *tracks) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != requestID) return;
            ++requestID;
            cancelRead = nil;
            completion([tracks isKindOfClass:NSArray.class] ? [tracks copy] : nil);
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (token != requestID) return;
        EACLibraryCancel();
        completion(nil);
    });
#else
    completion(nil);
#endif
}

void EACLibraryMetadata(NSString *sid, void (^completion)(NSDictionary *, BOOL)) {
    EACLibraryCancel();
#if EAC_LIBRARY_BRIDGE && EAC_LIBRARY_METADATA
    NSUInteger token = requestID;
    EeveePixieFetchLyricsMetadata([@"spotify:track:" stringByAppendingString:sid], ^(NSDictionary *row) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != requestID) return;
            ++requestID;
            if (![row isKindOfClass:NSDictionary.class] || [[row objectForKey:@"unavailable"] isEqual:@(YES)]) {
                completion(nil, row != nil);
                return;
            }
            NSString *name = [row objectForKey:@"name"], *artist = [row objectForKey:@"artist_name"];
            BOOL valid = [name isKindOfClass:NSString.class] && name.length && name.length <= 512 &&
                         [artist isKindOfClass:NSString.class] && artist.length && artist.length <= 512;
            completion(valid ? @{@"title":[name copy], @"artists":@[[artist copy]]} : nil, NO);
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (token != requestID) return;
        ++requestID;
        completion(nil, YES);
    });
#else
    completion(nil, YES);
#endif
}
