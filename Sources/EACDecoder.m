#import "EACDecoder.h"
#import "EACStorage.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreMedia/CoreMedia.h>

static const NSUInteger pcmLimit = 64 * 1024 * 1024;

static NSData *checked(NSData *pcm, unsigned rate, NSString **reason, BOOL *retryable) {
    if (pcm.length >= pcmLimit) {
        *reason = @"Аудио превышает лимит 64 МБ после декодирования";
        *retryable = NO;
        return nil;
    }
    if (pcm.length < rate * 4) {
        *reason = @"В файле меньше секунды звука";
        return nil;
    }
    return pcm;
}

static NSData *decodeFile(NSURL *url, unsigned rate, NSString **reason, BOOL *retryable) {
    ExtAudioFileRef file = NULL;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)url, &file);
    if (status) {
        *reason = [NSString stringWithFormat:@"Не удалось открыть аудио (%d)", (int)status];
        return nil;
    }
    AudioStreamBasicDescription fmt = {
        .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        .mBytesPerPacket = 4, .mFramesPerPacket = 1, .mBytesPerFrame = 4,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 16
    };
    status = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                     sizeof fmt, &fmt);
    if (status) {
        ExtAudioFileDispose(file);
        *reason = [NSString stringWithFormat:@"Ошибка преобразования в %u Гц (%d)", rate, (int)status];
        return nil;
    }
    NSMutableData *pcm = [NSMutableData data];
    int16_t block[8192];
    while (!status && pcm.length < pcmLimit) {
        AudioBufferList buffers = {1, {{2, sizeof block, block}}};
        UInt32 frames = 4096;
        status = ExtAudioFileRead(file, &frames, &buffers);
        if (status || !frames) break;
        [pcm appendBytes:block length:4 * frames];
    }
    ExtAudioFileDispose(file);
    if (status) {
        *reason = [NSString stringWithFormat:@"Ошибка чтения аудио (%d)", (int)status];
        return nil;
    }
    return checked(pcm, rate, reason, retryable);
}

// Fragmented MP4 can have an empty initial sample table. Read all fragments
// through AVFoundation instead of accepting a short prefix from ExtAudioFile.
static NSData *decodeMovie(NSURL *url, unsigned rate, NSString **reason, BOOL *retryable) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (!track) {
        *reason = @"В MP4 нет доступной аудиодорожки";
        return nil;
    }
    NSError *error = nil;
    AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&error];
    if (!reader) {
        *reason = [NSString stringWithFormat:@"Ошибка открытия MP4 (%ld)", (long)error.code];
        return nil;
    }
    NSDictionary *format = @{AVFormatIDKey:@(kAudioFormatLinearPCM), AVSampleRateKey:@(rate),
        AVNumberOfChannelsKey:@2, AVLinearPCMBitDepthKey:@16, AVLinearPCMIsFloatKey:@NO,
        AVLinearPCMIsBigEndianKey:@NO, AVLinearPCMIsNonInterleaved:@NO};
    AVAssetReaderAudioMixOutput *output = [[AVAssetReaderAudioMixOutput alloc]
        initWithAudioTracks:@[track] audioSettings:format];
    if (!output || ![reader canAddOutput:output]) {
        *reason = @"iOS не поддерживает эту аудиодорожку";
        *retryable = NO;
        return nil;
    }
    output.alwaysCopiesSampleData = NO;
    [reader addOutput:output];
    NSMutableData *pcm = [NSMutableData data];
    if ([reader startReading]) {
        for (;;) @autoreleasepool {
            CMSampleBufferRef sample = [output copyNextSampleBuffer];
            if (!sample) break;
            CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
            size_t bytes = block ? CMBlockBufferGetDataLength(block) : 0;
            CMAudioFormatDescriptionRef description = CMSampleBufferGetFormatDescription(sample);
            const AudioStreamBasicDescription *fmt = description ?
                CMAudioFormatDescriptionGetStreamBasicDescription(description) : NULL;
            if (bytes >= pcmLimit - pcm.length) {
                CFRelease(sample);
                [reader cancelReading];
                *reason = @"Аудио превышает лимит 64 МБ после декодирования";
                *retryable = NO;
                return nil;
            }
            BOOL valid = fmt && fmt->mFormatID == kAudioFormatLinearPCM &&
                fmt->mSampleRate == rate && fmt->mChannelsPerFrame == 2 &&
                fmt->mBitsPerChannel == 16 && fmt->mBytesPerFrame == 4 &&
                (fmt->mFormatFlags & kAudioFormatFlagIsSignedInteger) &&
                !(fmt->mFormatFlags & (kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsBigEndian)) &&
                bytes == 4 * (size_t)CMSampleBufferGetNumSamples(sample);
            if (valid && bytes) {
                NSUInteger offset = pcm.length;
                [pcm increaseLengthBy:bytes];
                valid = CMBlockBufferCopyDataBytes(block, 0, bytes, (uint8_t *)pcm.mutableBytes + offset) == 0;
            }
            CFRelease(sample);
            if (!valid) {
                [reader cancelReading];
                *reason = @"Ошибка преобразования звука MP4";
                return nil;
            }
        }
    }
    if (reader.status != AVAssetReaderStatusCompleted) {
        *reason = [NSString stringWithFormat:@"Ошибка чтения MP4 (%ld)", (long)reader.error.code];
        return nil;
    }
    return checked(pcm, rate, reason, retryable);
}

NSData *EACDecodeAudio(NSURL *url, unsigned rate, NSString **reason, BOOL *retryable) {
    *retryable = YES;
    if ([url.pathExtension isEqual:@"m4a"] || EACIsMP4(url))
        return decodeMovie(url, rate, reason, retryable);
    return decodeFile(url, rate, reason, retryable);
}
