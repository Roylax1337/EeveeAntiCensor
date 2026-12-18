#pragma once
#import <Foundation/Foundation.h>

// Called only on the serial worker for EACNative's private cache.
BOOL EACMakeRoom(NSURL *folder, NSSet *protectedNames, uint64_t limit, uint64_t incoming);
unsigned EACRetryDelay(unsigned failures);
