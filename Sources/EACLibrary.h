#pragma once
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

// Main queue only. The optional library provider never owns playback or files.
// One outstanding request. Cancellation suppresses late replies.
// Build-time capability. Runtime availability requires a successful list read.
BOOL EACLibrarySupported(void);
BOOL EACLibraryHasMetadata(void);
void EACLibraryRead(void (^completion)(NSArray *uris));
void EACLibraryMetadata(NSString *sid, void (^completion)(NSDictionary *info, BOOL unavailable));
void EACLibraryCancel(void);
void EACLibraryObserve(dispatch_block_t changed);
