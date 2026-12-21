#pragma once
#import <Foundation/Foundation.h>

// Serial worker only. Interleaved signed 16-bit stereo at the render rate.
NSData *EACDecodeAudio(NSURL *url, unsigned rate, NSString **reason, BOOL *retryable);
