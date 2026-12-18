#pragma once
#import <Foundation/Foundation.h>

#import "EACBridge.h"
bool EACReady(void);
bool EACRender(float * _Nonnull * _Nonnull lanes, unsigned channels,
               unsigned frames, double rate);

@class EACCatalog;
void EACDisplayCatalog(EACCatalog * _Nonnull index);
void EACDisplayMatch(EACCatalog * _Nonnull index, NSString * _Nonnull sid, NSDictionary * _Nullable info);
void EACSaveRowNames(NSDictionary * _Nonnull names);
