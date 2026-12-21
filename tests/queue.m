#import "EACQueue.h"
#import "EACCatalog.h"
#include <assert.h>
#include <stdio.h>

static NSString *const first = @"1111111111111111111111";
static NSString *const second = @"2222222222222222222222";
static NSString *const third = @"3333333333333333333333";
static NSString *const fourth = @"4444444444444444444444";

static NSString *uri(NSString *key) {
    return [@"spotify:track:" stringByAppendingString:key];
}

static void testSnapshot(void) {
    NSMutableString *title = [@"Song" mutableCopy];
    NSDictionary *song = @{@"uri":uri(second), @"name":title, @"durationMs":@190000,
                           @"artists":@[@"Lead", @{@"name":@"Guest"}]};
    NSMutableArray *list = [NSMutableArray arrayWithArray:@[uri(first), @{@"track":song},
                                                            @{@"URI":uri(third)}, uri(fourth)]];
    NSArray *entries = EACQueueSnapshot(list);
    assert(entries.count == 3);
    for (NSString *key in @[@"nextTracks", @"nextItems", @"upcomingTracks"]) {
        assert([EACQueueSnapshot(@{key:list}) isEqual:entries]);
    }
    assert(EACQueueSnapshot(@{}) == nil && EACQueueSnapshot(nil) == nil);
    assert([EACQueueSnapshot(@{@"nextTracks":@[]}) isEqual:@[]]);
    assert([[entries.firstObject objectForKey:@"id"] isEqual:first]);
    assert([[entries.lastObject objectForKey:@"id"] isEqual:third]);
    [title appendString:@" changed"];
    [list removeAllObjects];
    NSDictionary *info = EACQueuedInfo(entries, second);
    assert([[info objectForKey:@"title"] isEqual:@"Song"]);
    assert([[info objectForKey:@"artists"] count] == 2);
    assert(!EACQueuedInfo(entries, first) && !EACQueuedInfo(entries, fourth));
    // A skip or shuffle may promote any queued track, with less metadata.
    NSArray *fresh = EACQueueSnapshot(@[@{@"uri":uri(second), @"name":@"Song", @"artistName":@"Lead"},
                                        uri(fourth), uri(first)]);
    NSArray *merged = EACMergeQueue(fresh, entries);
    assert([EACQueuedInfo(merged, second) isEqual:info]);
    assert(!EACQueuedInfo(merged, fourth));
    assert(!EACMergeQueue(@[], entries).count);

    for (id unsupported in @[NSNull.null, @"spotify:track:bad", @"spotify:episode:1111111111111111111111",
                             @{@"track":song, @"isAd":@1}, @{@"URI":uri(first), @"isLocal":@1}]) {
        NSArray *gap = EACQueueSnapshot(@[unsupported, uri(second), uri(third), uri(fourth)]);
        assert(gap.count == 3 && ![gap.firstObject count]);
        assert([[[gap objectAtIndex:1] objectForKey:@"id"] isEqual:second]);
        assert([[gap.lastObject objectForKey:@"id"] isEqual:third]);
    }
}

static void testReservations(void) {
    NSSet *excluded = [NSSet setWithObject:second];
    NSMutableSet *used = [NSMutableSet setWithObject:@"1"]; // current song
    NSURL *same = [NSURL URLWithString:@"https://example.org/tracks/1"];
    NSURL *url = [NSURL URLWithString:@"https://example.org/tracks/123"];
    NSURL *mirror = [NSURL URLWithString:@"https://alt.example.org/tracks/123"];
    assert(!EACReserveQueuedFile(first, same, excluded, used));
    assert(!EACReserveQueuedFile(first, nil, excluded, used));
    assert(!EACReserveQueuedFile(second, url, excluded, used));
    assert(EACReserveQueuedFile(third, url, excluded, used));
    assert(!EACReserveQueuedFile(third, url, excluded, used));
    assert(!EACReserveQueuedFile(fourth, mirror, excluded, used));
    assert(used.count == 2);
}

static void testPlans(void) {
    // All combinations of skipped (absent/excluded/failed), warm, active and missing.
    for (unsigned n = 0; n < 64; ++n) {
        EACFileState s[] = {n & 3, (n >> 2) & 3, (n >> 4) & 3};
        EACQueuePlan plan = EACPlanQueue(s);
        assert(plan.preview == (s[0] == EACOnDisk));
        if (s[0] == EACFetching || s[1] == EACFetching || s[2] == EACFetching)
            assert(plan.download == -1);
        else
            assert(plan.download == (s[0] == EACNeedsFile ? 0 : s[1] == EACNeedsFile ? 1 :
                                     s[2] == EACNeedsFile ? 2 : -1));
    }
    EACFileState s[] = {EACNeedsFile, EACNeedsFile, EACNeedsFile};
    for (int i = 0; i < 3; ++i) {
        assert(EACPlanQueue(s).download == i);
        s[i] = EACFetching;
        assert(EACPlanQueue(s).download == -1);
        s[i] = EACOnDisk;
    }
    assert(EACPlanQueue(s).download == -1 && EACPlanQueue(s).preview);
    s[0] = EACSkip; // No audio for the next track, even when both later files are warm.
    assert(!EACPlanQueue(s).preview);
    s[1] = EACNeedsFile;
    assert(EACPlanQueue(s).download == 1);
    s[1] = EACFetching;
    s[0] = EACNeedsFile; // Retry during the second download.
    assert(EACPlanQueue(s).download == -1);
    s[1] = EACOnDisk;
    assert(EACPlanQueue(s).download == 0);
}

int main(void) {
    @autoreleasepool {
        testSnapshot();
        testReservations();
        testPlans();
        puts("Queue snapshots, reordered credits, invalid slots and 64 prefetch states passed");
    }
}
