#import "EACQueue.h"
#import "EACCatalog.h"
#import "EACStorage.h"
#include <math.h>

id EACField(id obj, NSString *key) {
    @try {
        id value = nil;
        if ([obj isKindOfClass:NSDictionary.class]) value = [obj objectForKey:key];
        else if ([obj respondsToSelector:NSSelectorFromString(key)]) value = [obj valueForKey:key];
        if (value != NSNull.null) return value;
    } @catch (NSException *exception) {}
    return nil;
}

NSNumber *EACNumber(id obj, NSString *key) {
    id value = EACField(obj, key);
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

static BOOL unsupported(id obj) {
    return [EACNumber(obj, @"isAd") boolValue] || [EACNumber(obj, @"isPodcast") boolValue] ||
           [EACNumber(obj, @"isEpisode") boolValue] || [EACNumber(obj, @"isLocal") boolValue];
}

NSString *EACTrackID(id obj) {
    if (unsupported(obj)) return nil;
    id uri = [obj isKindOfClass:NSString.class] || [obj isKindOfClass:NSURL.class] ? obj :
             (EACField(obj, @"URI") ?: EACField(obj, @"uri"));
    id plain = [uri isKindOfClass:NSString.class] ? uri : EACField(uri, @"absoluteString");
    NSString *key = nil;
    if ([plain isKindOfClass:NSString.class]) {
        if ([plain length] != 36 || ![plain hasPrefix:@"spotify:track:"]) return nil;
        key = [plain substringFromIndex:14];
    } else {
        // Eevee's SPTURL protocol also exposes a bare track identifier.
        key = EACField(uri, @"spt_trackIdentifier");
    }
    if (![key isKindOfClass:NSString.class] || key.length != 22) return nil;
    return [key rangeOfString:@"^[A-Za-z0-9]{22}$" options:NSRegularExpressionSearch].location == 0 ? [key copy] : nil;
}

// Take a value snapshot on the observer thread. Player objects are never
// retained across callbacks. SPTPlayerTrack exposes trackTitle and artistName.
static NSString *nameValue(id obj) {
    return [obj isKindOfClass:NSString.class] && [obj length] && [obj length] <= 512 ? [obj copy] : nil;
}

NSDictionary *EACMetadata(id track, NSNumber *duration) {
    if ([track isKindOfClass:NSString.class] || [track isKindOfClass:NSURL.class]) return nil;
    id raw = EACField(track, @"metadata");
    NSDictionary *meta = [raw isKindOfClass:NSDictionary.class] ? raw : nil;
    NSString *title = nameValue(EACField(track, @"trackTitle")) ?: nameValue(EACField(track, @"name")) ?:
                      nameValue(EACField(track, @"title")) ?: nameValue([meta objectForKey:@"name"]) ?: nameValue([meta objectForKey:@"title"]);
    if (!title) return nil;
    NSMutableOrderedSet *artists = [NSMutableOrderedSet orderedSet];
    id list = EACField(track, @"artists");
    if (![list isKindOfClass:NSArray.class] || ![list count]) list = [meta objectForKey:@"artists"];
    if ([list isKindOfClass:NSArray.class]) {
        for (id artist in list) {
            NSString *name = nameValue(artist) ?: nameValue(EACField(artist, @"name"));
            if (name) [artists addObject:name];
            if (artists.count >= 16) break;
        }
    }
    NSString *primary = nameValue(EACField(track, @"artistName")) ?: nameValue([meta objectForKey:@"artist_name"]) ?:
                        nameValue(EACField(track, @"artistTitle")) ?: nameValue(EACField(track, @"artist"));
    if (primary) [artists addObject:primary];
    // Spotify can expose only the lead in artistName, with remaining artists
    // stored separately in the metadata for the exact same track.
    NSString *credit = nameValue([meta objectForKey:@"artist_name"]);
    if (credit) [artists addObject:credit];
    for (unsigned i = 1; i < 16 && artists.count < 16; ++i) {
        NSString *guest = nameValue([meta objectForKey:[NSString stringWithFormat:@"artist_name:%u", i]]);
        if (!guest) break;
        [artists addObject:guest];
    }
    if (!artists.count) return nil;
    double ms = EACNumber(track, @"durationMs").doubleValue;
    if (!ms) {
        double value = (duration ?: EACNumber(track, @"duration")).doubleValue;
        ms = value > 10000 ? value : value * 1000;
    }
    if (!isfinite(ms) || ms < 1000 || ms >= 86400000) ms = 0;
    id release = EACField(track, @"album");
    NSString *album = nameValue([meta objectForKey:@"album_name"]) ?: nameValue([meta objectForKey:@"album_title"]) ?:
                      nameValue(EACField(track, @"albumTitle")) ?: nameValue(EACField(track, @"albumName")) ?:
                      nameValue(EACField(release, @"name")) ?: nameValue(EACField(release, @"title"));
    id uri = [meta objectForKey:@"album_uri"] ?: EACField(track, @"albumURI") ?: EACField(release, @"URI") ?: EACField(release, @"uri");
    NSString *albumID = EACAlbumID([uri isKindOfClass:NSURL.class] ? [uri absoluteString] : nameValue(uri));
    return @{@"title":title, @"artists":artists.array, @"durationMS":@(ms),
             @"album":album ?: @"", @"albumID":albumID ?: @"",
             @"albumArtist":nameValue([meta objectForKey:@"album_artist_name"]) ?: primary ?: artists.firstObject};
}

static NSArray *nextItems(id queue) {
    if (!queue) return nil;
    if ([queue isKindOfClass:NSArray.class]) return queue;
    for (NSString *name in @[@"nextTracks", @"nextItems", @"upcomingTracks"]) {
        id list = EACField(queue, name);
        if ([list isKindOfClass:NSArray.class]) return list;
    }
    return nil;
}

NSArray<NSDictionary *> *EACQueueSnapshot(id queue) {
    NSArray *list = nextItems(queue);
    if (!list) return nil;
    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:EACQueueDepth];
    @try {
        NSUInteger count = MIN(list.count, (NSUInteger)EACQueueDepth);
        for (NSUInteger i = 0; i < count; ++i) {
            id item = [list objectAtIndex:i];
            id track = EACField(item, @"track") ?: item;
            NSString *key = item != track && unsupported(item) ? nil : EACTrackID(track);
            NSDictionary *info = key ? EACMetadata(track, nil) : nil;
            [entries addObject:info ? @{@"id":key, @"info":info} : key ? @{@"id":key} : @{}];
        }
    } @catch (NSException *exception) {
        // A mutable player queue changed during observation. Never use a partial snapshot.
        return @[];
    }
    return entries;
}

NSDictionary *EACQueuedInfo(NSArray<NSDictionary *> *entries, NSString *key) {
    if (!key) return nil;
    for (NSDictionary *entry in entries) {
        if ([key isEqual:[entry objectForKey:@"id"]] && [entry objectForKey:@"info"])
            return [entry objectForKey:@"info"];
    }
    return nil;
}

NSArray<NSDictionary *> *EACMergeQueue(NSArray<NSDictionary *> *fresh, NSArray<NSDictionary *> *previous) {
    NSMutableArray *merged = [NSMutableArray arrayWithCapacity:fresh.count];
    for (NSDictionary *entry in fresh) {
        NSString *key = [entry objectForKey:@"id"];
        NSDictionary *info = EACTrackInfo(key, [entry objectForKey:@"info"], key, EACQueuedInfo(previous, key));
        [merged addObject:info ? @{@"id":key, @"info":info} : entry];
    }
    return merged;
}

BOOL EACReserveQueuedFile(NSString *key, NSURL *url, NSSet *excluded, NSMutableSet *reserved) {
    NSString *name = url.lastPathComponent;
    if (!key || [excluded containsObject:key] || !EACValidTrackKey(name) || [reserved containsObject:name])
        return NO;
    [reserved addObject:name];
    return YES;
}

EACQueuePlan EACPlanQueue(const EACFileState states[EACQueueDepth]) {
    EACQueuePlan plan = {.preview = states[0] == EACOnDisk, .download = -1};
    for (int i = 0; i < EACQueueDepth; ++i) {
        if (states[i] == EACFetching) {
            plan.download = -1; // Finish the active prefetch, including after a reorder.
            break;
        }
        if (states[i] == EACNeedsFile && plan.download < 0) plan.download = i;
    }
    return plan;
}
