#pragma once
#import <Foundation/Foundation.h>

enum { EACQueueDepth = 3 };

id EACField(id object, NSString *key);
NSNumber *EACNumber(id object, NSString *key);
NSString *EACTrackID(id track);
NSDictionary *EACMetadata(id track, NSNumber *duration);

// nil means no queue was supplied. An empty array explicitly clears the queue.
// Empty dictionaries preserve the positions of ads, episodes and unknown items.
NSArray<NSDictionary *> *EACQueueSnapshot(id queue);
NSDictionary *EACQueuedInfo(NSArray<NSDictionary *> *entries, NSString *key);
NSArray<NSDictionary *> *EACMergeQueue(NSArray<NSDictionary *> *fresh, NSArray<NSDictionary *> *previous);

NSArray *EACNextVisibleRows(NSArray *rows, NSString *current, NSString *title);
NSURL *EACQueueHint(NSDictionary *entry, NSDictionary *row, NSCache *byID, NSSet *excluded);

// Aliases and mirrored URLs can share a single cache filename.
BOOL EACReserveQueuedFile(NSString *key, NSURL *url, NSSet *excluded, NSMutableSet *reserved);

// Only slot zero may supply audio to the gapless transition. Later slots
// populate the disk cache and can never move into that slot by filtering.
typedef enum { EACSkip, EACOnDisk, EACFetching, EACNeedsFile } EACFileState;
typedef struct { BOOL preview; int download; } EACQueuePlan;
EACQueuePlan EACPlanQueue(const EACFileState states[EACQueueDepth]);

// A downloaded library contains only canonical music URIs. nil means a bad
// response, distinct from an empty collection or an all-excluded collection.
NSArray<NSString *> *EACDownloadedIDs(NSArray *uris, NSSet *excluded);
