#import "EACCatalog.h"

static NSString *text(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static NSArray *array(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}

static NSString *normalize(id value) {
    NSString *s = text(value);
    if (!s.length || s.length > 512) return @"";
    s = s.lowercaseString.decomposedStringWithCanonicalMapping;
    s = [s stringByReplacingOccurrencesOfString:@"[\\u0300-\\u036f]" withString:@""
                                       options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    s = [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"[^\\p{L}\\p{Nd}]+" withString:@" "
                                       options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static BOOL validID(NSString *key) {
    return key.length && key.length <= 14 &&
        [key rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location == NSNotFound;
}

static BOOL validLink(NSString *key, NSString *url) {
    if (!validID(key) || url.length > 200 || ![url.lastPathComponent isEqual:key]) return NO;
    NSString *pattern = @"^https://raw[.]githubusercontent[.]com/(Hazzz895/FckCensorData|fcensor-data/FkCensorData_[0-9]+)/refs/heads/main/tracks/[0-9]+\\z";
    return [url rangeOfString:pattern options:NSRegularExpressionSearch].location == 0;
}

static void add(NSMutableDictionary *index, NSString *name, NSDictionary *entry) {
    NSMutableArray *items = [index objectForKey:name];
    if (!items) {
        items = [NSMutableArray array];
        [index setObject:items forKey:name];
    }
    [items addObject:entry];
}

// Masked titles are matched literally in order, never as user-provided regex.
static BOOL fits(NSString *name, NSArray *parts) {
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < parts.count; ++i) {
        NSString *part = [parts objectAtIndex:i];
        if (!part.length) continue;
        NSRange found = [name rangeOfString:part options:0 range:NSMakeRange(start, name.length - start)];
        if (found.location == NSNotFound || (!i && found.location)) return NO;
        start = NSMaxRange(found);
    }
    return start && (![text(parts.lastObject) length] || [name hasSuffix:parts.lastObject]);
}

@implementation EACCatalog
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches {
    self = [super init];
    if (!self) return nil;
    NSMutableDictionary *links = [NSMutableDictionary dictionary];
    NSMutableDictionary *titles = [NSMutableDictionary dictionary];
    NSMutableDictionary *artists = [NSMutableDictionary dictionary];
    NSMutableDictionary *ids = [NSMutableDictionary dictionary];
    for (id row in array(rows)) @autoreleasepool {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSString *key = text([row objectForKey:@"id"]), *link = text([row objectForKey:@"url"]);
        if ([links objectForKey:key] || !validLink(key, link)) continue;
        NSString *name = normalize([row objectForKey:@"t"]);
        NSMutableSet *names = [NSMutableSet set];
        for (id artist in array([row objectForKey:@"a"])) {
            NSString *normalized = normalize(artist);
            if (normalized.length) [names addObject:normalized];
        }
        NSURL *url = [NSURL URLWithString:link];
        if (!url) continue;
        [links setObject:url forKey:key];
        if (!name.length || !names.count) continue;
        NSDictionary *entry = @{@"title":name, @"artists":names, @"url":url};
        add(titles, name, entry);
        for (NSString *artist in names) add(artists, artist, entry);
    }
    // Known public pair for Перевес, absent from the upstream Spotify table.
    NSURL *known = [links objectForKey:@"119296544"];
    if (known) [ids setObject:known forKey:@"4urwKQrRumxyl1uhkmHJsI"];
    for (id pair in array(matches)) {
        if (![pair isKindOfClass:NSDictionary.class]) continue;
        NSString *sid = text([pair objectForKey:@"spotify_id"]);
        NSURL *url = [links objectForKey:text([pair objectForKey:@"yandex_id"])];
        if (url && sid.length == 22 && [text([pair objectForKey:@"status"]) hasPrefix:@"verified_"] &&
            ![ids objectForKey:sid]) [ids setObject:url forKey:sid];
    }
    _count = links.count;
    _byID = [ids copy];
    _byTitle = [titles copy];
    _byArtist = [artists copy];
    return self;
}

- (NSUInteger)count { return _count; }
- (NSUInteger)pairCount { return _byID.count; }

- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists {
    if (text(spotifyID).length != 22) return nil;
    NSURL *direct = [_byID objectForKey:spotifyID];
    if (direct) return direct;
    return [self lookupTitle:title artists:artists];
}

- (NSURL *)lookupTitle:(NSString *)title artists:(NSArray *)artists {
    NSString *name = normalize(title);
    if (!name.length) return nil;
    NSMutableSet *names = [NSMutableSet set];
    for (id artist in array(artists)) {
        NSString *normalized = normalize(artist);
        if (normalized.length) [names addObject:normalized];
    }
    if (!names.count) return nil;
    NSURL *result = nil;
    for (NSDictionary *entry in [_byTitle objectForKey:name]) {
        if (![names intersectsSet:[entry objectForKey:@"artists"]]) continue;
        NSURL *candidate = [entry objectForKey:@"url"];
        if (result && ![result isEqual:candidate]) return nil;
        result = candidate;
    }
    if (result || [title rangeOfString:@"*"].location == NSNotFound) return result;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in [title componentsSeparatedByString:@"*"]) [parts addObject:normalize(part)];
    for (NSString *artist in names) {
        for (NSDictionary *entry in [_byArtist objectForKey:artist]) {
            if (!fits([entry objectForKey:@"title"], parts)) continue;
            NSURL *candidate = [entry objectForKey:@"url"];
            if (result && ![result isEqual:candidate]) return nil;
            result = candidate;
        }
    }
    return result;
}

- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines {
    NSURL *direct = text(spotifyID).length == 22 ? [_byID objectForKey:spotifyID] : nil;
    if (direct) return direct;
    if (!lines.count || lines.count > 16) return nil;

    NSMutableArray *parts = [NSMutableArray array];
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (id raw in lines) {
        NSString *line = [text(raw) stringByTrimmingCharactersInSet:space];
        if (!line.length || line.length > 512 || [line isEqual:@"E"] || [line isEqual:@"•"]) continue;
        for (NSString *piece in [line componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSString *part = [piece stringByTrimmingCharactersInSet:space];
            if (part.length && ![parts containsObject:part]) [parts addObject:part];
            if (parts.count > 16) return nil;
        }
    }
    if (parts.count == 1) {
        // VoiceOver can expose a single "title, artist" label.
        NSString *only = parts.firstObject;
        NSRange sep = [only rangeOfString:@", "];
        if (sep.location == NSNotFound) sep = [only rangeOfString:@" • "];
        if (sep.location == NSNotFound) sep = [only rangeOfString:@" · "];
        if (sep.location == NSNotFound) return nil;
        parts = [@[[only substringToIndex:sep.location], [only substringFromIndex:NSMaxRange(sep)]] mutableCopy];
    }
    if (parts.count < 2) return nil;
    NSString *title = parts.firstObject;
    NSMutableArray *artists = [NSMutableArray array];
    for (NSUInteger i = 1; i < parts.count; ++i) {
        NSString *line = [parts objectAtIndex:i];
        if ([line hasPrefix:@"E "]) line = [line substringFromIndex:2];
        for (NSString *group in [line componentsSeparatedByCharactersInSet:
                [NSCharacterSet characterSetWithCharactersInString:@"•·‧"]]) {
            [artists addObject:group];
            [artists addObjectsFromArray:[group componentsSeparatedByString:@", "]];
        }
    }
    return [self lookupTitle:title artists:artists];
}
@end

NSString *EACRowID(NSString *value) {
    if (!text(value).length || value.length > 512) return nil;
    NSRange match = [value rangeOfString:@"(?:spotify:track:|open[.]spotify[.]com/(?:intl-[a-zA-Z-]+/)?track/)[a-zA-Z0-9]{22}(?![a-zA-Z0-9])"
                                 options:NSRegularExpressionSearch];
    if (match.location == NSNotFound) return nil;
    return [value substringWithRange:NSMakeRange(NSMaxRange(match) - 22, 22)];
}


static NSRegularExpression *regex(NSString *pattern) {
    return [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
}

NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html) {
    if (![manifest isKindOfClass:NSDictionary.class] || !text(readme).length) return @[];
    NSMutableDictionary *links = [NSMutableDictionary dictionary];
    for (id group in array([manifest objectForKey:@"sources"])) {
        if (![group isKindOfClass:NSDictionary.class]) continue;
        for (id store in array([group objectForKey:@"tracksStorages"])) @autoreleasepool {
            if (![store isKindOfClass:NSDictionary.class]) continue;
            NSString *pattern = text([store objectForKey:@"urlTemplate"]);
            if (pattern.length > 200 || ![pattern hasSuffix:@"/tracks/%%"]) continue;
            if (![pattern hasPrefix:@"https://"]) pattern = [@"https://" stringByAppendingString:pattern];
            if (!validLink(@"1", [pattern stringByReplacingOccurrencesOfString:@"%%" withString:@"1"])) continue;
            NSMutableArray *keys = [NSMutableArray arrayWithArray:array([store objectForKey:@"trackIds"])];
            id tracks = [store objectForKey:@"tracks"];
            if ([tracks isKindOfClass:NSDictionary.class]) [keys addObjectsFromArray:[tracks allKeys]];
            for (id item in keys) {
                id raw = [item isKindOfClass:NSDictionary.class] ? [item objectForKey:@"id"] : item;
                NSString *key = [raw isKindOfClass:NSNumber.class] ? [raw stringValue] : text(raw);
                if (validID(key) && ![links objectForKey:key])
                    [links setObject:[pattern stringByReplacingOccurrencesOfString:@"%%" withString:key] forKey:key];
            }
        }
    }
    NSRegularExpression *track = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/track/([0-9]+)\">([^<]+)</a>"
        : @"\\[([^|]{1,512}?)\\]\\(https://music[.]yandex[.]ru/track/([0-9]+)\\)");
    NSRegularExpression *artist = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/artist/[0-9]+\">([^<]+)</a>"
        : @"\\[([^|]{1,256}?)\\]\\(https://music[.]yandex[.]ru/artist/[0-9]+\\)");
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *line in [readme componentsSeparatedByString:html ? @"</tr>" : @"\n"]) @autoreleasepool {
        if (line.length > 8192) continue;
        NSTextCheckingResult *hit = [track firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
        if (!hit) continue;
        NSString *key = [line substringWithRange:[hit rangeAtIndex:html ? 1 : 2]];
        NSString *link = [links objectForKey:key];
        if (!link) continue;
        NSString *title = [line substringWithRange:[hit rangeAtIndex:html ? 2 : 1]];
        NSUInteger pos = NSMaxRange(hit.range);
        NSMutableArray *names = [NSMutableArray array];
        for (NSTextCheckingResult *m in [artist matchesInString:line options:0 range:NSMakeRange(pos, line.length-pos)])
            [names addObject:[line substringWithRange:[m rangeAtIndex:1]]];
        if (title.length && names.count) {
            [result addObject:@{@"id":key, @"url":link, @"t":title, @"a":names}];
            [links removeObjectForKey:key];
        }
    }
    return result;
}

@implementation EACMatchCount
- (instancetype)initWithTotal:(NSUInteger)total {
    self = [super init];
    if (self) {
        _total = total;
        _seen = [NSMutableIndexSet new];
        _matches = [NSMutableIndexSet new];
    }
    return self;
}
- (void)record:(NSUInteger)row matched:(BOOL)matched {
    if (row >= _total) return;
    [_seen addIndex:row];
    if (matched) [_matches addIndex:row];
    else [_matches removeIndex:row];
}
- (BOOL)seenRow:(NSUInteger)row { return [_seen containsIndex:row]; }
- (NSUInteger)checked { return _seen.count; }
- (NSUInteger)matched { return _matches.count; }
- (NSString *)caption {
    if (!_seen.count) return @"E  …";
    return [NSString stringWithFormat:@"E  %@%lu", _seen.count == _total ? @"" : @"≥",
            (unsigned long)_matches.count];
}
@end
