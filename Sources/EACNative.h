#pragma once
#import <Foundation/Foundation.h>

#import "EACBridge.h"

@interface EACTransferInfo : NSObject
@property(nonatomic, copy, nullable) NSString *caption;
@property(nonatomic, copy, nullable) NSString *reason;
@property(nonatomic) int signal;
@property(nonatomic) BOOL catalogRetry;
@property(nonatomic) NSUInteger retryID;
@end

void EACReadPlayerStatus(void (^ _Nonnull completion)(EACStatus, NSString * _Nullable, bool excluded,
                                                      bool available, EACTransferInfo * _Nullable transfer));
void EACRetryAudio(NSString * _Nonnull key, NSUInteger retryID);
void EACSetTrackExcluded(NSString * _Nonnull key, bool excluded);
bool EACReady(void);
bool EACRender(float * _Nonnull * _Nonnull lanes, unsigned channels,
               unsigned frames, double rate);

@class EACCatalog;
void EACRememberSource(EACCatalog * _Nonnull index, NSString * _Nonnull key, NSURL * _Nonnull url);
void EACVisibleQueue(EACCatalog * _Nonnull index, NSString * _Nonnull ownerID, NSArray<NSDictionary *> * _Nonnull rows);
void EACDisplayCatalog(EACCatalog * _Nonnull index);
void EACDisplayResult(EACCatalog * _Nonnull index, NSString * _Nonnull sid,
                      NSDictionary * _Nullable info, NSURL * _Nullable source);
void EACSaveRowNames(NSDictionary * _Nonnull names);
