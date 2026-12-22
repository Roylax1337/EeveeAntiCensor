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

static void testDownloads(void) {
    NSSet *excluded = [NSSet setWithObject:second];
    assert(!EACDownloadedIDs(nil, excluded));
    assert(!EACDownloadedIDs(@[NSNull.null, @"spotify:track:short", @"spotify:episode:1111111111111111111111",
                               @"spotify:track:111111111111111111111/", @{@"uri":uri(first)}], excluded));
    assert([EACDownloadedIDs(@[], excluded) isEqual:@[]]);
    assert([EACDownloadedIDs(@[uri(second)], excluded) isEqual:@[]]);
    NSArray *rows = @[uri(first), uri(first), uri(second), @42, uri(fourth), uri(third), uri(first)];
    NSArray *expected = @[first, fourth, third];
    assert([EACDownloadedIDs(rows, excluded) isEqual:expected]);
    // Library size is independent of the three player prefetch slots.
    assert(EACDownloadedIDs(rows, nil).count == 4);
}

static void testSnapshot(void) {
    NSMutableString *title = [@"Song" mutableCopy];
    NSDictionary *song = @{@"uri":uri(second), @"name":title, @"durationMs":@190000,
                           @"artists":@[@"Lead", @{@"name":@"Guest"}]};
    NSMutableArray *list = [NSMutableArray arrayWithArray:@[uri(first), @{@"track":song},
                                                            @{@"URI":uri(third)}, uri(fourth)]];
    NSArray *entries = EACQueueSnapshot(list);
    assert(entries.count == 3);
    NSArray *mixed = EACQueueSnapshot(@{@"nextTracks":@[], @"nextItems":list});
    assert([mixed isEqual:entries]);
    NSArray *nested = EACQueueSnapshot(@{@"nextItems":@[], @"playerQueue":@{@"upcomingItems":list}});
    assert([nested isEqual:entries]);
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

static void testIncompleteQueue(void) {
    // IDs are deliberately absent from the verified mapping. The displayed
    // credits must resolve both tracks, even if the native event has only IDs.
    EACCatalog *catalog = [[EACCatalog alloc] initWithRows:@[
        @{@"id":@"68070362", @"t":@"baby mama", @"a":@[@"скриптонит", @"раида"],
          @"url":@"https://raw.githubusercontent.com/fcensor-data/FkCensorData_12/refs/heads/main/tracks/68070362"},
        @{@"id":@"48592062", @"t":@"цепи", @"a":@[@"скриптонит", @"104"],
          @"url":@"https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/tracks/48592062"}
    ] matches:@[]];
    NSURL *baby = [catalog matchRow:second lines:@[@"Baby mama", @"Skryptonite, Райда"]];
    NSURL *chains = [catalog matchRow:third lines:@[@"Цепи", @"Skryptonite, 104"]];
    assert([baby.lastPathComponent isEqual:@"68070362"]);
    assert([chains.lastPathComponent isEqual:@"48592062"]);
    assert(![catalog lookup:second title:nil artists:nil]);
    NSDictionary *title = @{@"trackName":@"Baby mama", @"artistNames":@[@"Skryptonite", @"Райда"]};
    NSArray *wrapped = EACQueueSnapshot(@{@"nextTracks":@{@"items":@[
        @{@"track":uri(second), @"metadata":@{@"title":@"Baby mama", @"artist_name":@"Skryptonite"}},
        @{@"trackURI":uri(third), @"playable":@{@"name":@"Цепи", @"artists":@[@"Skryptonite", @"104"]}},
        @{@"trackIdentifier":fourth, @"track":title}
    ]}});
    assert([[catalog prefetchForInfo:EACQueuedInfo(wrapped, second)] isEqual:baby]);
    assert([[catalog prefetchForInfo:EACQueuedInfo(wrapped, third)] isEqual:chains]);
    assert([[catalog prefetchForInfo:EACQueuedInfo(wrapped, fourth)] isEqual:baby]);
    NSArray *names = EACQueueSnapshot(@[title, @{@"track":title, @"isPodcast":@1},
                                         @{@"track":title, @"uri":@"spotify:episode:0000000000000000000000"}]);
    assert([[catalog prefetchForInfo:[names.firstObject objectForKey:@"info"]] isEqual:baby]);
    assert(![names.firstObject objectForKey:@"id"] && ![[names objectAtIndex:1] count] && ![names.lastObject count]);
    NSArray *conflict = EACQueueSnapshot(@[@{@"track":uri(first), @"uri":uri(second)}]);
    assert(![conflict.firstObject count]);

    NSDictionary *now = @{@"id":first, @"title":@"Москва любит..."};
    NSDictionary *row = @{@"title":@"Baby mama", @"source":baby};
    NSArray *visible = EACNextVisibleRows(@[now, row, @{@"source":chains}, @{}, @{@"source":baby}], first, nil);
    assert(visible.count == 3 && [visible.firstObject isEqual:row] && ![visible.lastObject count]);
    assert([EACNextVisibleRows(@[row], first, @"Москва любит...").firstObject isEqual:row]);
    assert(!EACNextVisibleRows(@[row], first, @"Baby mama").count);
    NSArray *ids = EACQueueSnapshot(@[uri(second), uri(third)]);
    NSCache *byID = [NSCache new];
    NSSet *nothing = [NSSet set];
    assert([EACQueueHint(nil, row, byID, nothing) isEqual:baby]);
    assert([EACQueueHint(ids.firstObject, row, byID, nothing) isEqual:baby]);
    assert([EACQueueHint(ids.lastObject, [visible objectAtIndex:1], byID, nothing) isEqual:chains]);
    assert(!EACQueueHint(ids.firstObject, @{@"id":third, @"source":chains}, byID, nothing));
    [byID setObject:baby forKey:second];
    assert([EACQueueHint(ids.firstObject, nil, byID, nothing) isEqual:baby]);
    NSSet *excluded = [NSSet setWithObject:second];
    assert(!EACQueueHint(ids.firstObject, row, byID, excluded));
    assert(!EACQueueHint(nil, row, byID, excluded));
    assert(![catalog lookup:second title:nil artists:nil]); // Still no playback mapping.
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
        testDownloads();
        testSnapshot();
        testIncompleteQueue();
        testReservations();
        testPlans();
        puts("Queue snapshots, sparse IDs, visible rows, reordered credits, invalid slots and 64 prefetch states passed");
    }
}
