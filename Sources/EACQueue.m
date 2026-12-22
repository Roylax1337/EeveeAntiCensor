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
    NSString *title = nameValue(EACField(track, @"trackTitle")) ?: nameValue(EACField(track, @"trackName")) ?:
                      nameValue(EACField(track, @"name")) ?:
                      nameValue(EACField(track, @"title")) ?: nameValue([meta objectForKey:@"name"]) ?: nameValue([meta objectForKey:@"title"]);
    if (!title) return nil;
    NSMutableOrderedSet *artists = [NSMutableOrderedSet orderedSet];
    id list = EACField(track, @"artists") ?: EACField(track, @"artistNames");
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

// A queue wrapper can hold the URI while the nested track holds the title,
// or the other way round. Use only track-specific keys for bare IDs.
static NSString *queuedID(id item) {
    NSString *key = EACTrackID(item);
    if (key || !item || [item isKindOfClass:NSString.class] || [item isKindOfClass:NSURL.class]) return key;
    id uri = EACField(item, @"trackURI") ?: EACField(item, @"trackUri");
    if (uri) return EACTrackID(uri);
    id meta = EACField(item, @"metadata");
    if ([meta isKindOfClass:NSDictionary.class]) {
        NSString *nested = EACTrackID([meta objectForKey:@"uri"] ?: [meta objectForKey:@"track_uri"]);
        if (nested) return nested;
    }
    id raw = EACField(item, @"trackIdentifier") ?: EACField(item, @"trackID") ?: EACField(item, @"trackId");
    if ([raw isKindOfClass:NSString.class] && [raw length] == 22)
        return EACTrackID([@"spotify:track:" stringByAppendingString:raw]);
    return nil;
}

static NSArray *nextItems(id queue) {
    if (!queue) return nil;
    if ([queue isKindOfClass:NSArray.class]) return queue;
    NSArray *empty = nil;
    for (NSString *name in @[@"nextTracks", @"nextItems", @"upcomingTracks", @"upcomingItems", @"queuedTracks"]) {
        id list = EACField(queue, name);
        id items = [list isKindOfClass:NSArray.class] ? list :
                   (EACField(list, @"items") ?: EACField(list, @"tracks"));
        if (![items isKindOfClass:NSArray.class]) continue;
        if ([items count]) return items;
        empty = items;
    }
    return empty;
}

static NSDictionary *snapshotEntry(id item) {
    id track = EACField(item, @"track") ?: EACField(item, @"playable") ?: item;
    if (unsupported(item) || (track != item && unsupported(track))) return @{};
    NSString *inner = queuedID(track);
    NSString *outer = item != track ? queuedID(item) : nil;
    if (inner && outer && ![inner isEqual:outer]) return @{};
    NSString *key = inner ?: outer;
    NSDictionary *info = EACMetadata(track, nil);
    if (item != track) {
        NSDictionary *wrapper = EACMetadata(item, nil);
        info = key ? EACTrackInfo(key, info, key, wrapper) : (info ?: wrapper);
    }
    if (!key) {
        if (!info || [track isKindOfClass:NSString.class] || [track isKindOfClass:NSURL.class]) return @{};
        for (id part in @[track, item]) {
            if (EACField(part, @"URI") || EACField(part, @"uri") || EACField(part, @"trackURI") ||
                EACField(part, @"trackUri") || EACField(part, @"episode")) return @{};
        }
        return @{@"info":info};
    }
    return info ? @{@"id":key, @"info":info} : @{@"id":key};
}

NSArray<NSDictionary *> *EACQueueSnapshot(id queue) {
    NSArray *list = nextItems(queue);
    if (!list.count && ![queue isKindOfClass:NSArray.class]) {
        id child = EACField(queue, @"queue") ?: EACField(queue, @"playerQueue");
        list = nextItems(child) ?: list;
    }
    if (!list) return nil;
    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:EACQueueDepth];
    @try {
        NSUInteger count = MIN(list.count, (NSUInteger)EACQueueDepth);
        for (NSUInteger i = 0; i < count; ++i)
            [entries addObject:snapshotEntry([list objectAtIndex:i])];
    } @catch (NSException *exception) {
        return nil; // Do not clear the last valid queue on a transient read failure.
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

// Some queue sheets put the playing row in the same list, others put it in
// a separate header. Never filter out unmatched rows and shift later entries.
NSArray *EACNextVisibleRows(NSArray *rows, NSString *current, NSString *title) {
    NSDictionary *first = rows.firstObject;
    if (!first || !current) return @[];
    NSString *sid = [first objectForKey:@"id"];
    NSString *label = [first objectForKey:@"title"];
    BOOL includesCurrent = sid ? [sid isEqual:current] :
        (label.length && title.length && [label caseInsensitiveCompare:title] == NSOrderedSame);
    NSUInteger start = includesCurrent ? 1 : 0;
    return [rows subarrayWithRange:NSMakeRange(start, MIN((NSUInteger)EACQueueDepth, rows.count - start))];
}

// UI evidence is only a request to cache bytes. Never turn a list match into
// a verified ID, a playback decision, or the next-track PCM preview.
NSURL *EACQueueHint(NSDictionary *entry, NSDictionary *row, NSCache *byID, NSSet *excluded) {
    NSString *key = [entry objectForKey:@"id"];
    NSString *rowKey = [row objectForKey:@"id"];
    if (key && [excluded containsObject:key]) return nil;
    NSURL *known = key ? [byID objectForKey:key] : nil;
    if (known) return known;
    if (key && rowKey && ![key isEqual:rowKey]) return nil;
    if (rowKey && [excluded containsObject:rowKey]) return nil;
    if (!key && !rowKey && excluded.count) return nil;
    return [row objectForKey:@"source"];
}

BOOL EACReserveQueuedFile(NSString *key, NSURL *url, NSSet *excluded, NSMutableSet *reserved) {
    NSString *name = url.lastPathComponent;
    if ((key ? [excluded containsObject:key] : excluded.count > 0) || !EACValidTrackKey(name) || [reserved containsObject:name])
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

NSArray<NSString *> *EACDownloadedIDs(NSArray *uris, NSSet *excluded) {
    if (![uris isKindOfClass:NSArray.class]) return nil;
    NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
    BOOL valid = !uris.count;
    for (id uri in uris) {
        if (![uri isKindOfClass:NSString.class]) continue;
        NSString *sid = EACTrackID(uri);
        if (!sid) continue;
        valid = YES;
        if (![excluded containsObject:sid]) [tracks addObject:sid];
    }
    return valid ? tracks.array : nil;
}
