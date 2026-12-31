#import "EACCatalog.h"
#import "EACStorage.h"
#include <math.h>

static NSString *const kaifID = @"2zwC5ILW4sf0YX9oeb4xD1";
static NSString *const kaifSource = @"117219738";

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

// Add-ons 1.3.2 stores the edition in "v" separately from the base title.
// Use the same key for the catalog, the queue, playback and visible rows.
// The separator cannot occur in a normalized title.
static NSString *edition(NSString *value) {
    if ([value isEqual:@"rmx"] || [value isEqual:@"ремикс"]) return @"remix";
    if ([value isEqual:@"unplugged"] || [value isEqual:@"акустика"]) return @"acoustic";
    if ([value isEqual:@"speed up"] || [value isEqual:@"spedup"]) return @"sped up";
    if ([value isEqual:@"remastered"] || [value isEqual:@"ремастер"] ||
        [value isEqual:@"ремастеринг"] || [value isEqual:@"ремастиринг"]) return @"remaster";
    if ([value isEqual:@"лайв"]) return @"live";
    if ([value isEqual:@"демо"]) return @"demo";
    if ([value isEqual:@"инструментал"]) return @"instrumental";
    if ([value isEqual:@"кавер"]) return @"cover";
    if ([value isEqual:@"пиано"]) return @"piano";
    for (NSString *tag in @[@"remix", @"live", @"acoustic", @"instrumental", @"karaoke", @"cover",
                            @"radio edit", @"remaster", @"sped up", @"slowed", @"extended", @"demo",
                            @"edit", @"piano"]) {
        if ([value isEqual:tag]) return tag;
    }
    return nil;
}

static NSString *trackName(NSString *raw, NSArray *markers) {
    if (!text(raw).length || raw.length > 512) return @"";
    if (markers && (![markers isKindOfClass:NSArray.class] || markers.count > 16)) return @"";
    NSMutableSet *tags = [NSMutableSet set];
    NSString *base = raw;
    // Keep unrecognized suffixes (including named mixes) in the title.
    for (unsigned i = 0; i < 4; ++i) {
        if (![base hasSuffix:@")"] && ![base hasSuffix:@"]"] &&
            ![base containsString:@" - "] && ![base containsString:@" – "] &&
            ![base containsString:@" — "]) break;
        NSRange tail = [base rangeOfString:@"(?:\\s*\\([^()]+\\)|\\s*\\[[^\\[\\]]+\\]|\\s+[-–—]\\s+[^()\\[\\]–—-]+)\\s*$"
                                  options:NSRegularExpressionSearch];
        if (tail.location == NSNotFound || !tail.location) break;
        NSString *suffix = normalize([base substringFromIndex:tail.location]);
        NSString *tag = edition(suffix);
        if (!tag) break;
        [tags addObject:tag];
        base = [base substringToIndex:tail.location];
    }
    NSString *name = normalize(base);
    if (!name.length) return @"";
    for (id marker in markers) {
        NSString *word = normalize(marker);
        NSString *tag = edition(word);
        if (!tag) return @""; // Unknown editions still work by verified Spotify ID.
        // VM in the desktop index also labels literal titles like "You Only Live Once".
        NSString *padded = [NSString stringWithFormat:@" %@ ", name];
        if ([padded containsString:[NSString stringWithFormat:@" %@ ", word]] ||
            ([tag isEqual:@"acoustic"] && [padded containsString:@" unplugged "])) continue;
        [tags addObject:tag];
    }
    if (!tags.count) return name;
    if ([tags containsObject:@"radio edit"]) [tags removeObject:@"edit"];
    NSArray *ordered = [tags.allObjects sortedArrayUsingSelector:@selector(compare:)];
    return [name stringByAppendingFormat:@"|%@", [ordered componentsJoinedByString:@"|"]];
}

// Keep original spellings for exact matches. Only correct lookalike
// characters inside mixed-script words, in the direction of the majority.
static NSString *compact(NSString *name) {
    NSUInteger n = name.length;
    if (!n || n > 512) return name;
    unichar buf[512];
    [name getCharacters:buf range:NSMakeRange(0, n)];
    NSUInteger count = 0;
    for (NSUInteger start = 0; start < n;) {
        NSUInteger end = start, latin = 0, cyrillic = 0;
        while (end < n && buf[end] != ' ') {
            unichar c = buf[end++];
            if (c >= 'a' && c <= 'z') ++latin;
            if (c >= 0x0430 && c <= 0x044f) ++cyrillic;
        }
        if (latin && cyrillic) {
            NSString *from = latin > cyrillic ? @"авсенкмортху" : @"abcehkmoptxy";
            NSString *to = latin > cyrillic ? @"abcehkmoptxy" : @"авсенкмортху";
            for (NSUInteger i = start; i < end; i++) {
                NSUInteger j = [from rangeOfString:[name substringWithRange:NSMakeRange(i, 1)]].location;
                if (j != NSNotFound) buf[i] = [to characterAtIndex:j];
            }
        }
        while (start < end) buf[count++] = buf[start++];
        start = end + 1;
    }
    return [NSString stringWithCharacters:buf length:count];
}

// Russian artist names often use Latin credits in Spotify. normalize()
// already folds ё/й to е/и. Do not transliterate titles or guess translations.
static NSString *artistKey(NSString *name) {
    NSString *key = compact(name);
    if (key.length < 3) return key;
    // Only whole stage names. Never rewrite a substring in a different band.
    if ([key isEqual:@"skryptonite"] || [key isEqual:@"scriptonite"]) return @"skriptonit";
    if ([key isEqual:@"allj"] || [key isEqual:@"eldzhey"]) return @"eldzhei";
    if ([key isEqual:@"poshlayamolly"]) return @"poshlayamolli";
    static NSString *const letters[] = {
        @"a", @"b", @"v", @"g", @"d", @"e", @"zh", @"z", @"i", @"i", @"k", @"l",
        @"m", @"n", @"o", @"p", @"r", @"s", @"t", @"u", @"f", @"kh", @"ts", @"ch",
        @"sh", @"shch", @"", @"y", @"", @"e", @"yu", @"ya"
    };
    NSMutableString *latin = nil;
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < key.length; ++i) {
        unichar c = [key characterAtIndex:i];
        if (c < 0x0430 || c > 0x044f) continue;
        if (!latin) latin = [NSMutableString stringWithCapacity:key.length];
        if (i > start) [latin appendString:[key substringWithRange:NSMakeRange(start, i-start)]];
        [latin appendString:letters[c - 0x0430]];
        start = i+1;
    }
    if (!latin) return key;
    if (start < key.length) [latin appendString:[key substringFromIndex:start]];
    return latin.length >= 3 ? latin : key;
}

static NSSet *artistKeys(NSSet *names) {
    NSMutableSet *keys = [NSMutableSet set];
    for (NSString *artist in names) {
        NSString *key = artistKey(artist);
        if (key.length) [keys addObject:key];
    }
    return keys;
}

// The same credits may arrive as a list, a single artistName, or a label
// with no space after a comma. Keep the whole group name as a literal too.
static NSArray *creditParts(NSString *credit) {
    if (!text(credit).length || credit.length > 512) return @[];
    NSString *value = [credit stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    if ([value containsString:@"&"] || [value rangeOfString:@"feat" options:NSCaseInsensitiveSearch].length ||
        [value rangeOfString:@"ft" options:NSCaseInsensitiveSearch].length) {
        value = [value stringByReplacingOccurrencesOfString:@"(?i)\\s+(?:feat\\.?|ft\\.?|&)\\s+"
                                               withString:@"," options:NSRegularExpressionSearch
                                                    range:NSMakeRange(0, value.length)];
    }
    NSArray *parts = [value componentsSeparatedByCharactersInSet:
                         [NSCharacterSet characterSetWithCharactersInString:@",;、，"]];
    return parts.count <= 16 ? parts : @[];
}

// A queue entry can be richer than the subsequent player callback. Only
// combine snapshots of the same Spotify ID, title, lead and compatible length.
NSDictionary *EACTrackInfo(NSString *sid, NSDictionary *fresh, NSString *oldID, NSDictionary *prior) {
    if (!sid || ![sid isEqual:oldID] || !prior) return fresh;
    if (!fresh || [fresh isEqual:prior]) return prior;
    if (![[fresh objectForKey:@"title"] isEqual:[prior objectForKey:@"title"]]) return fresh;
    double ms = [[fresh objectForKey:@"durationMS"] doubleValue];
    double oldMS = [[prior objectForKey:@"durationMS"] doubleValue];
    if (ms > 0 && oldMS > 0 && fabs(ms - oldMS) > 2000) return fresh;
    NSArray *artists = array([fresh objectForKey:@"artists"]);
    NSArray *earlier = array([prior objectForKey:@"artists"]);
    NSArray *currentParts = creditParts(artists.firstObject);
    NSArray *oldParts = creditParts(earlier.firstObject);
    BOOL enrich = artists.count == 1 && currentParts.count == 1 &&
                  (earlier.count > 1 || oldParts.count > 1);
    if (!enrich && (ms || !oldMS)) return fresh;
    NSString *lead = artistKey(normalize(currentParts.firstObject));
    NSString *oldLead = artistKey(normalize(oldParts.firstObject));
    if (!lead.length || ![lead isEqual:oldLead]) return fresh;
    NSMutableDictionary *merged = [fresh mutableCopy];
    if (!ms && oldMS) [merged setObject:[prior objectForKey:@"durationMS"] forKey:@"durationMS"];
    if (enrich) [merged setObject:earlier forKey:@"artists"];
    return merged;
}

// One insertion, deletion, substitution or adjacent transposition in a long
// word. Numbers (parts, years, track numbers) may not be edited.
static BOOL oneTypo(NSString *a, NSString *b) {
    if (a.length > b.length) { NSString *t = a; a = b; b = t; }
    NSUInteger n = a.length;
    if (n < 7 || b.length > n + 1 || b.length > 128) return NO;
    NSUInteger i = 0;
    while (i < n && [a characterAtIndex:i] == [b characterAtIndex:i]) ++i;
    if (i == n && n == b.length) return NO;
    NSCharacterSet *letters = NSCharacterSet.letterCharacterSet;
    if (![letters characterIsMember:[b characterAtIndex:i]]) return NO;
    if (n != b.length)
        return [[a substringFromIndex:i] isEqual:[b substringFromIndex:i+1]];
    if (![letters characterIsMember:[a characterAtIndex:i]]) return NO;
    if ([[a substringFromIndex:i+1] isEqual:[b substringFromIndex:i+1]]) return YES;
    return i + 1 < n && [a characterAtIndex:i] == [b characterAtIndex:i+1] &&
           [a characterAtIndex:i+1] == [b characterAtIndex:i] &&
           [[a substringFromIndex:i+2] isEqual:[b substringFromIndex:i+2]];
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

static BOOL confirmed(NSDictionary *pair) {
    NSString *status = text([pair objectForKey:@"status"]);
    return [status hasPrefix:@"verified_"] || [status isEqual:@"Подтверждено"];
}

BOOL EACExplicitPrefix(NSString *value) {
    return value.length > 2 && [value characterAtIndex:0] == 'E' &&
           [NSCharacterSet.whitespaceCharacterSet characterIsMember:[value characterAtIndex:1]];
}

static NSCharacterSet *rowControls(void) {
    return [NSCharacterSet characterSetWithCharactersInString:
        @"\u00ad\u200b\u200e\u200f\u2060\u2066\u2067\u2068\u2069\ufeff\ufffc"];
}

@implementation EACCatalog
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches {
    return [self initWithRows:rows matches:matches durations:nil];
}

- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches durations:(NSDictionary *)durations {
    self = [super init];
    if (!self) return nil;
    _durations = [durations copy];
    NSMutableDictionary *links = [NSMutableDictionary dictionary];
    NSMutableDictionary *titles = [NSMutableDictionary dictionary];
    NSMutableDictionary *extras = [NSMutableDictionary dictionary];
    NSMutableDictionary *artists = [NSMutableDictionary dictionary];
    NSMutableDictionary *spellings = [NSMutableDictionary dictionary];
    NSMutableDictionary *ids = [NSMutableDictionary dictionary];
    NSMutableDictionary *editions = [NSMutableDictionary dictionary];
    // Some editions (e.g. Piano) exist only in the reviewed Spotify title.
    // Infer a suffix only if all confirmations for this source agree.
    NSMutableDictionary *reviewed = [NSMutableDictionary dictionary];
    for (id pair in array(matches)) {
        if (![pair isKindOfClass:NSDictionary.class] || !confirmed(pair) ||
            text([pair objectForKey:@"spotify_id"]).length != 22) continue;
        NSString *key = text([pair objectForKey:@"yandex_id"]);
        NSString *title = trackName([pair objectForKey:@"spotify_title"], nil);
        NSString *prior = [reviewed objectForKey:key];
        [reviewed setObject:prior && ![prior isEqual:title] ? @"" : title forKey:key];
    }
    for (id row in array(rows)) @autoreleasepool {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSString *key = text([row objectForKey:@"id"]), *link = text([row objectForKey:@"url"]);
        if ([links objectForKey:key] || !EACValidAudioLink(key, link)) continue;
        NSString *name = trackName([row objectForKey:@"t"], [row objectForKey:@"v"]);
        NSString *verified = [reviewed objectForKey:key];
        if (name.length && [verified hasPrefix:[name stringByAppendingString:@"|"]]) name = verified;
        NSRange separator = [name rangeOfString:@"|"];
        if (separator.location != NSNotFound)
            [editions setObject:[name substringFromIndex:separator.location] forKey:key];
        NSMutableOrderedSet *ordered = [NSMutableOrderedSet orderedSet];
        for (id artist in array([row objectForKey:@"a"])) {
            NSString *normalized = normalize(artist);
            if (normalized.length) [ordered addObject:normalized];
        }
        NSSet *names = [NSSet setWithArray:ordered.array];
        NSURL *url = [NSURL URLWithString:link];
        if (!url) continue;
        [links setObject:url forKey:key];
        if (!name.length || !names.count) continue;
        NSString *keyTitle = compact(name);
        BOOL fallback = [[row objectForKey:@"fallback"] isEqual:@(YES)];
        NSDictionary *entry = @{@"title":name, @"artists":names, @"url":url, @"compact":keyTitle,
                                @"credits":artistKeys(names), @"primary":artistKey(ordered.firstObject),
                                @"fallback":@(fallback)};
        add(fallback ? extras : titles, name, entry);
        add(spellings, keyTitle, entry);
        for (NSString *artist in names) add(artists, artist, entry);
    }
    NSMutableSet *rejected = [NSMutableSet set];
    NSMutableDictionary *rejectedTitles = [NSMutableDictionary dictionary];
    // Known public pair for Перевес, absent from the upstream Spotify table.
    NSURL *known = [links objectForKey:@"119296544"];
    if (known) [ids setObject:known forKey:@"4urwKQrRumxyl1uhkmHJsI"];
    for (id pair in array(matches)) {
        if (![pair isKindOfClass:NSDictionary.class]) continue;
        NSString *sid = text([pair objectForKey:@"spotify_id"]);
        NSURL *url = [links objectForKey:text([pair objectForKey:@"yandex_id"])];
        if (sid.length != 22) continue;
        if ([[pair objectForKey:@"status"] isEqual:@"Не совпадает"]) {
            // A rejected ID must not fall back to the remix under the same title.
            [rejected addObject:sid];
            NSString *title = trackName([pair objectForKey:@"spotify_title"], nil);
            if (!title.length) continue;
            NSMutableSet *names = [rejectedTitles objectForKey:title] ?: [NSMutableSet set];
            for (id artist in array([pair objectForKey:@"artists"])) {
                NSString *name = normalize(artist);
                if (name.length) [names addObject:name];
            }
            [rejectedTitles setObject:names forKey:title];
        } else if (url && confirmed(pair)) {
            NSURL *prior = [ids objectForKey:sid];
            if (prior && ![prior isEqual:url]) [rejected addObject:sid];
            else [ids setObject:url forKey:sid];
        }
    }
    // Public Spotify metadata uses "Slava KPSS". Support compact rows with
    // only a URI, but never override a reviewed mapping or hard-code a URL.
    NSURL *kaif = [links objectForKey:kaifSource];
    if (kaif && ![ids objectForKey:kaifID]) {
        for (NSDictionary *entry in [titles objectForKey:normalize(@"Кайфоград")]) {
            if ([kaif isEqual:[entry objectForKey:@"url"]] &&
                [[entry objectForKey:@"artists"] containsObject:@"слава кпсс"])
                [ids setObject:kaif forKey:kaifID];
        }
    }
    [ids removeObjectsForKeys:rejected.allObjects];
    NSMutableSet *blocked = [NSMutableSet set];
    for (NSString *title in rejectedTitles) [blocked addObject:compact(title)];
    _rejectedSpellings = [blocked copy];
    _spellingTitles = [spellings copy];
    _editionByID = [editions copy];
    _rejectedIDs = [rejected copy];
    _rejectedTitles = [rejectedTitles copy];
    _count = links.count;
    _byID = [ids copy];
    _byTitle = [titles copy];
    _extraTitles = [extras copy];
    _byArtist = [artists copy];
    _rowTitles = [NSMutableDictionary new];
    _learned = [NSMutableDictionary new];
    _observedIDs = [NSMutableDictionary new];
    // Beta 1 stored only IDs. Recover display names from verified pairs
    // without reading the mutable, main-thread-only row index.
    NSMutableDictionary *displayNames = [NSMutableDictionary dictionary];
    if ([[_byID objectForKey:@"4urwKQrRumxyl1uhkmHJsI"] isEqual:known])
        [displayNames setObject:@{@"title":@"Перевес", @"artist":@"163ONMYNECK, SEEMEE"}
                         forKey:@"4urwKQrRumxyl1uhkmHJsI"];
    if ([[_byID objectForKey:kaifID] isEqual:kaif])
        [displayNames setObject:@{@"title":@"Кайфоград", @"artist":@"Slava KPSS"} forKey:kaifID];
    // Other verified pairs can already provide a distinct Spotify title.
    for (id pair in array(matches)) {
        if (![pair isKindOfClass:NSDictionary.class] ||
            !confirmed(pair)) continue;
        NSString *key = text([pair objectForKey:@"spotify_id"]);
        if (![[[_byID objectForKey:key] lastPathComponent] isEqual:[pair objectForKey:@"yandex_id"]]) continue;
        NSString *title = text([pair objectForKey:@"spotify_title"]);
        if (title.length && title.length <= 512) {
            NSMutableArray *names = [NSMutableArray array];
            for (id artist in array([pair objectForKey:@"artists"])) {
                if (text(artist).length && text(artist).length <= 512) [names addObject:artist];
                if (names.count == 16) break;
            }
            [displayNames setObject:@{@"title":title, @"artist":[names componentsJoinedByString:@", "]} forKey:key];
        }
        [self rememberRow:key title:[pair objectForKey:@"spotify_title"] artists:[pair objectForKey:@"artists"]];
    }
    // A saved row can have only the new Spotify title while both catalog
    // titles still use the old one. Seed these display names before playback
    // only while the exact reviewed ID pair is present and unambiguous.
    for (NSDictionary *alias in @[
        @{@"sid":@"18PfjGbeWbadWdC7djNxgM", @"source":@"30212997",
          @"title":@"Хата", @"artists":@[@"Yanix", @"ATL"]},
        @{@"sid":@"4FC3B2ogUmH7TJVo9gHNZC", @"source":@"123382745",
          @"title":@"В этой оу е", @"artists":@[@"СЕРЕГА ПИРАТ"]}
    ]) {
        NSString *sid = [alias objectForKey:@"sid"];
        if (![[[_byID objectForKey:sid] lastPathComponent] isEqual:[alias objectForKey:@"source"]]) continue;
        NSString *title = [alias objectForKey:@"title"];
        NSArray *names = [alias objectForKey:@"artists"];
        [self rememberRow:sid title:title artists:names];
        [displayNames setObject:@{@"title":title, @"artist":[names componentsJoinedByString:@", "]} forKey:sid];
    }
    // A verified alias can veto an incompatible text match but must never
    // authorize a replacement for a different ID. UI additions stay private.
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
    for (NSString *name in _rowTitles) [snapshot setObject:[[_rowTitles objectForKey:name] copy] forKey:name];
    _reviewedTitles = [snapshot copy];
    _displayNames = [displayNames copy];
    _sourceIDs = [NSSet setWithArray:links.allKeys];
    _albumIDs = [NSMutableSet set];
    _albumNames = [NSMutableDictionary dictionary];
    // The title track alone cannot establish that an album contains it.
    // These are separate catalog members of Slava KPSS release 23755687.
    [self importAlbums:@[@{@"title":@"Ангельское True", @"artist":@"Slava KPSS",
                           @"members":@[@"107970516", @"107970523", @"107769753", @"107970505",
                                        @"105333543", @"104798552", @"107970506", @"107970520"]}]];
    // Only new names observed on this device need persistence.
    [_learned removeAllObjects];
    return self;
}

static NSArray *albumKey(NSString *title, NSString *artist) {
    NSString *name = normalize(title), *credit = artistKey(normalize(artist));
    return name.length && credit.length ? @[name, credit] : nil;
}

- (void)importAlbums:(NSArray *)albums {
    for (id release in array(albums)) {
        if (![release isKindOfClass:NSDictionary.class]) continue;
        for (id key in array([release objectForKey:@"members"])) {
            if (![_sourceIDs containsObject:key]) continue;
            [self rememberAlbum:nil title:[release objectForKey:@"title"] artist:[release objectForKey:@"artist"]];
            break;
        }
    }
}

- (BOOL)rememberAlbum:(NSString *)albumID title:(NSString *)title artist:(NSString *)artist {
    BOOL identified = text(albumID).length == 22;
    BOOL added = identified && ![_albumIDs containsObject:albumID] && _albumIDs.count < 4096;
    if (added) [_albumIDs addObject:albumID];
    NSArray *key = albumKey(title, artist);
    if (!key || _albumNames.count >= 4096) return added;
    NSString *old = [_albumNames objectForKey:key];
    if (old && (old.length || !identified)) return added;
    [_albumNames setObject:identified ? albumID : @"" forKey:key];
    return YES;
}

- (BOOL)hasAlbum:(NSString *)albumID title:(NSString *)title artist:(NSString *)artist {
    if (albumID && [_albumIDs containsObject:albumID]) return YES;
    NSArray *key = albumKey(title, artist);
    NSString *known = key ? [_albumNames objectForKey:key] : nil;
    // A different Spotify URI is a different edition, even with identical text.
    return known && (!known.length || !albumID.length || [known isEqual:albumID]);
}

- (NSDictionary *)displayNameForID:(NSString *)spotifyID { return [_displayNames objectForKey:spotifyID]; }
- (NSUInteger)count { return _count; }
- (NSUInteger)pairCount { return _byID.count; }

- (BOOL)useTransientSyncForID:(NSString *)spotifyID source:(NSURL *)source decodedSeconds:(double)seconds {
    // Кайфоград has different low-frequency content in the two releases.
    // Allow codec padding, but never opt in via a title match or a new ID.
    return [spotifyID isEqual:kaifID] && [source.lastPathComponent isEqual:kaifSource] &&
           [source isEqual:[_byID objectForKey:spotifyID]] && fabs(seconds - 153.6) <= .25;
}

- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists {
    return [self lookup:spotifyID title:title artists:artists durationMS:0];
}

- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration {
    if (text(spotifyID).length != 22 || [_rejectedIDs containsObject:spotifyID]) return nil;
    NSURL *direct = [_byID objectForKey:spotifyID];
    if (direct) return direct;
    return [self lookupTitle:title artists:artists useRowNames:NO durationMS:duration];
}

// A shared guest alone must not join two collaborations with different
// leads. Spotify sometimes swaps the order or only supplies one credit.
static BOOL compatibleArtists(NSDictionary *entry, NSString *lead, NSSet *names) {
    NSSet *credits = [entry objectForKey:@"credits"];
    return !lead.length || credits.count < 2 || [credits containsObject:lead] ||
           [artistKeys(names) containsObject:[entry objectForKey:@"primary"]];
}

// Ties between different recordings need independent evidence. One shared
// artist or two almost identical durations are not enough to pick a version.
- (NSURL *)resolve:(NSArray *)entries artists:(NSSet *)names primary:(NSString *)primary
        durationMS:(double)duration found:(BOOL *)found {
    NSURL *first = nil;
    BOOL tied = NO;
    for (NSDictionary *entry in entries) {
        if (![names intersectsSet:[entry objectForKey:@"artists"]]) continue;
        if (!compatibleArtists(entry, primary, names)) continue;
        NSURL *candidate = [entry objectForKey:@"url"];
        if (first && ![first isEqual:candidate]) { tied = YES; break; }
        first = candidate;
    }
    *found = first != nil;
    if (!tied) return first;

    NSURL *byCredits = nil, *byTime = nil, *byLead = nil;
    BOOL leadTie = NO, creditTie = NO, timeUnclear = !isfinite(duration) || duration <= 0;
    for (NSDictionary *entry in entries) {
        NSSet *credits = [entry objectForKey:@"artists"];
        if (![names intersectsSet:credits]) continue;
        if (!compatibleArtists(entry, primary, names)) continue;
        NSURL *candidate = [entry objectForKey:@"url"];
        if (primary.length && [primary isEqual:[entry objectForKey:@"primary"]]) {
            if (byLead && ![byLead isEqual:candidate]) leadTie = YES;
            byLead = candidate;
        }
        if (credits.count >= 2 && [credits isSubsetOfSet:names]) {
            if (byCredits && ![byCredits isEqual:candidate]) creditTie = YES;
            byCredits = candidate;
        }
        if (timeUnclear) continue;
        id value = [_durations objectForKey:candidate.lastPathComponent];
        if (![value isKindOfClass:NSNumber.class] || [value doubleValue] <= 0) {
            timeUnclear = YES;
            continue;
        }
        double delta = fabs([value doubleValue] - duration);
        if (delta <= 1000) {
            if (byTime && ![byTime isEqual:candidate]) timeUnclear = YES;
            byTime = candidate;
        } else if (delta < 4000) timeUnclear = YES;
    }
    if (creditTie) byCredits = nil;
    if (timeUnclear) byTime = nil;
    if (leadTie) byLead = nil;
    if (byCredits && byTime && ![byCredits isEqual:byTime]) return nil;
    NSURL *result = byCredits ?: byTime;
    if (byLead && result && ![byLead isEqual:result]) return nil;
    return result ?: byLead;
}

// Only try alternate spellings after all normal lookups have missed.
// Even a perfect duration cannot break a tie between approximate matches.
- (NSURL *)alternateTitle:(NSString *)name compact:(NSString *)key artists:(NSSet *)names
                  primary:(NSString *)primary durationMS:(double)duration {
    if (!key.length || [_rejectedSpellings containsObject:key]) return nil;
    NSArray *entries = [_spellingTitles objectForKey:key];
    NSSet *credits = entries.count ? artistKeys(names) : nil;
    NSURL *result = nil;
    for (NSDictionary *entry in entries) {
        if (key.length < 5 && ![name isEqual:[entry objectForKey:@"title"]]) continue;
        if (![credits intersectsSet:[entry objectForKey:@"credits"]] ||
            !compatibleArtists(entry, primary, names)) continue;
        NSURL *candidate = [entry objectForKey:@"url"];
        if (result && ![result isEqual:candidate]) return nil;
        result = candidate;
    }
    if (!isfinite(duration) || duration <= 0) return result;
    if (result) {
        id length = [_durations objectForKey:result.lastPathComponent];
        if ([length isKindOfClass:NSNumber.class] && fabs([length doubleValue] - duration) > 2000) return nil;
        return result;
    }

    // True typing errors require an exact second field and independent
    // duration evidence. These lookups run on the player worker, never
    // during scrolling or on the audio thread.
    if ([name containsString:@"|"]) return nil;
    if (key.length >= 7) {
        for (NSString *artist in names) {
            for (NSDictionary *entry in [_byArtist objectForKey:artist]) {
                if (!compatibleArtists(entry, primary, names)) continue;
                NSString *other = [entry objectForKey:@"compact"];
                if ([other containsString:@"|"] || !oneTypo(key, other)) continue;
                // Do not turn a separate suffix or edition into a typo.
                if (!oneTypo(name, [entry objectForKey:@"title"])) continue;
                if ([_rejectedSpellings containsObject:other]) return nil;
                NSURL *candidate = [entry objectForKey:@"url"];
                if (result && ![result isEqual:candidate]) return nil;
                result = candidate;
            }
        }
    }
    for (NSDictionary *entry in entries) {
        if (key.length < 5 || ![[entry objectForKey:@"title"] isEqual:name]) continue;
        for (NSString *artist in credits) {
            for (NSString *other in [entry objectForKey:@"credits"]) {
                if (!oneTypo(artist, other)) continue;
                NSURL *candidate = [entry objectForKey:@"url"];
                if (result && ![result isEqual:candidate]) return nil;
                result = candidate;
            }
        }
    }
    if (!result) return nil;
    id length = [_durations objectForKey:result.lastPathComponent];
    if (![length isKindOfClass:NSNumber.class] || !isfinite([length doubleValue]) ||
        [length doubleValue] < 1000 || fabs([length doubleValue] - duration) > 1000) return nil;
    return result;
}

- (NSURL *)lookupTitle:(NSString *)title artists:(NSArray *)artists useRowNames:(BOOL)useRowNames
            durationMS:(double)duration {
    NSString *name = trackName(title, nil);
    if (!name.length) return nil;
    NSArray *entries = [_byTitle objectForKey:name];
    NSArray *aliases = useRowNames ? [_rowTitles objectForKey:name] : nil;
    NSArray *extras = [_extraTitles objectForKey:name];
    BOOL masked = [title containsString:@"*"];
    NSString *key = nil;
    if (!entries.count && !aliases.count && !extras.count && !masked &&
        ([title containsString:@"("] || [title containsString:@"["])) {
        // Spotify can include an artist credit in the title. Never strip
        // live/remix labels or weaken a reviewed rejection. Try only once.
        if ([_rejectedTitles objectForKey:name]) return nil;
        NSString *pattern = @"(?i)\\s+[\\[(](?:feat|ft)\\.?\\s+[^\\[\\]()]+[\\])]";
        NSRange credit = [title rangeOfString:pattern options:NSRegularExpressionSearch];
        if (credit.location != NSNotFound) {
            NSString *base = [title stringByReplacingCharactersInRange:credit withString:@""];
            if ([base rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound) return nil;
            // Keep the entire version suffix on either side of the guest name.
            if (NSMaxRange(credit) < title.length && ![trackName(base, nil) containsString:@"|"]) return nil;
            NSString *guest = [title substringWithRange:credit];
            if ([guest rangeOfString:@"(?i)\\b(?:remix|rmx|live|acoustic|slowed|remaster(?:ed)?|edit|demo|instrumental)\\b"
                             options:NSRegularExpressionSearch].location != NSNotFound) return nil;
            return [self lookupTitle:base artists:artists useRowNames:useRowNames durationMS:duration];
        }
    }
    if (!entries.count && !aliases.count && !extras.count && !masked) {
        key = compact(name);
        if (![_spellingTitles objectForKey:key] && !(duration > 0 && key.length >= 7)) return nil;
    }
    NSMutableSet *names = [NSMutableSet set];
    NSMutableSet *literal = [NSMutableSet set];
    NSString *primary = nil;
    for (id artist in array(artists)) {
        NSString *normalized = normalize(artist);
        if (!normalized.length) continue;
        [literal addObject:normalized];
        [names addObject:normalized];
        NSArray *parts = creditParts(artist);
        for (NSString *part in parts) {
            NSString *value = parts.count == 1 ? normalized : normalize(part);
            if (!value.length) continue;
            if (!primary) primary = artistKey(value);
            [names addObject:value];
            if (names.count > 64) return nil;
        }
    }
    NSSet *rejected = [_rejectedTitles objectForKey:name];
    if (!names.count || (rejected && [artistKeys(names) intersectsSet:artistKeys(rejected)])) return nil;
    // On playback a reviewed display alias only participates as a conflict
    // check. A different regional Spotify ID still needs catalog evidence.
    NSArray *reviewed = [_reviewedTitles objectForKey:name];
    if (aliases.count) entries = entries ? [entries arrayByAddingObjectsFromArray:aliases] : aliases;
    BOOL found = NO;
    NSURL *result = nil;
    if (literal.count == 1 && names.count > 1) {
        result = [self resolve:entries artists:literal primary:artistKey(literal.anyObject)
                   durationMS:duration found:&found];
    }
    if (!found) result = [self resolve:entries artists:names primary:primary durationMS:duration found:&found];
    if (!useRowNames && reviewed.count) {
        for (NSDictionary *alias in reviewed) {
            if (![names intersectsSet:[alias objectForKey:@"artists"]]) continue;
            if (![[alias objectForKey:@"url"] isEqual:result]) return nil;
        }
    }
    if (found) return result;
    if (masked) {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSString *part in [title componentsSeparatedByString:@"*"]) [parts addObject:normalize(part)];
        for (NSString *artist in names) {
            for (NSDictionary *entry in [_byArtist objectForKey:artist]) {
                if (!compatibleArtists(entry, primary, names)) continue;
                if ([[entry objectForKey:@"fallback"] boolValue] || [[entry objectForKey:@"title"] containsString:@"|"] ||
                    !fits([entry objectForKey:@"title"], parts)) continue;
                NSURL *candidate = [entry objectForKey:@"url"];
                if (result && ![result isEqual:candidate]) return nil;
                result = candidate;
            }
        }
    }
    if (result) return result;
    result = [self resolve:extras artists:names primary:primary durationMS:duration found:&found];
    if (found || masked) return result;
    return [self alternateTitle:name compact:key ?: compact(name) artists:names primary:primary durationMS:duration];
}

- (NSURL *)prefetchForInfo:(NSDictionary *)info {
    if (!text([info objectForKey:@"title"]).length || !array([info objectForKey:@"artists"]).count) return nil;
    return [self lookupTitle:[info objectForKey:@"title"] artists:[info objectForKey:@"artists"]
                 useRowNames:NO durationMS:[[info objectForKey:@"durationMS"] doubleValue]];
}

- (BOOL)rememberRow:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists {
    NSURL *url = [_byID objectForKey:text(spotifyID)];
    if (!url || !text(title).length || !array(artists).count || artists.count > 20) return NO;
    NSString *name = trackName(title, nil);
    if (!name.length) return NO;
    NSString *editionKey = [_editionByID objectForKey:url.lastPathComponent];
    if (editionKey) {
        NSRange split = [name rangeOfString:@"|"];
        if (split.location == NSNotFound || ![[name substringFromIndex:split.location] isEqual:editionKey]) return NO;
    }
    NSMutableOrderedSet *ordered = [NSMutableOrderedSet orderedSet];
    for (id artist in artists) {
        NSString *value = normalize(artist);
        if (value.length) [ordered addObject:value];
    }
    if (!ordered.count) return NO;
    NSSet *names = [NSSet setWithArray:ordered.array];
    // Only retain names that are missing from the original catalog.
    for (NSDictionary *entry in [_byTitle objectForKey:name]) {
        if ([url isEqual:[entry objectForKey:@"url"]] &&
            [names isSubsetOfSet:[entry objectForKey:@"artists"]]) return NO;
    }
    NSDictionary *entry = @{@"url":url, @"artists":[names copy],
                            @"primary":artistKey(ordered.firstObject)};
    if ([[_rowTitles objectForKey:name] containsObject:entry]) return NO;
    add(_rowTitles, name, entry);
    [_learned setObject:@{@"id":url.lastPathComponent, @"title":title, @"artists":ordered.array}
                 forKey:spotifyID];
    return YES;
}

// Do not promote a text match to a verified ID in the playback catalog or
// save listening history. Keep it only for the lifetime of this UI index.
- (BOOL)observeTrack:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration {
    NSURL *url = [self lookup:spotifyID title:title artists:artists durationMS:duration];
    return url && [self recordPlayback:spotifyID source:url];
}

- (BOOL)recordPlayback:(NSString *)spotifyID source:(NSURL *)url {
    if (text(spotifyID).length != 22 || [_byID objectForKey:spotifyID] ||
        [_rejectedIDs containsObject:spotifyID]) return NO;
    id prior = [_observedIDs objectForKey:spotifyID];
    id result = url ?: NSNull.null;
    if ([prior isEqual:result]) return NO;
    if (!prior && _observedIDs.count >= 4096) [_observedIDs removeAllObjects];
    [_observedIDs setObject:result forKey:spotifyID];
    return YES;
}

- (NSDictionary *)savedRowNames { return [_learned copy]; }

- (void)restoreRowNames:(NSDictionary *)saved {
    if (![saved isKindOfClass:NSDictionary.class]) return;
    for (NSString *sid in saved) {
        id record = [saved objectForKey:sid];
        if (![record isKindOfClass:NSDictionary.class]) continue;
        // No cached title may revive a removed or reassigned mapping.
        if (![[[_byID objectForKey:sid] lastPathComponent] isEqual:[record objectForKey:@"id"]]) continue;
        [self rememberRow:sid title:[record objectForKey:@"title"] artists:[record objectForKey:@"artists"]];
    }
}

- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines {
    if (spotifyID && [_rejectedIDs containsObject:spotifyID]) return nil;
    NSURL *direct = text(spotifyID).length == 22 ? [_byID objectForKey:spotifyID] : nil;
    if (direct) return direct;
    id seen = spotifyID ? [_observedIDs objectForKey:spotifyID] : nil;
    if (seen) return seen == NSNull.null ? nil : seen;
    if (!lines.count || lines.count > 16) return nil;

    NSMutableArray *parts = [NSMutableArray array];
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (id raw in lines) {
        NSString *line = text(raw);
        if (!line.length || line.length > 512) continue;
        for (NSString *piece in [line componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSString *part = [piece stringByTrimmingCharactersInSet:space];
            // VoiceOver can insert direction controls and inline artwork into a name.
            if ([part rangeOfCharacterFromSet:rowControls()].location != NSNotFound)
                part = [[[part componentsSeparatedByCharactersInSet:rowControls()] componentsJoinedByString:@""]
                        stringByTrimmingCharactersInSet:space];
            if (!part.length || [part isEqual:@"E"] || [part isEqual:@"•"]) continue;
            // A title and the artist below it can legitimately be identical.
            [parts addObject:part];
            if (parts.count > 16) return nil;
        }
    }
    if (!parts.count) return nil;
    if (parts.count > 1) {
        NSURL *match = [self rowTitle:parts.firstObject subtitles:[parts subarrayWithRange:NSMakeRange(1, parts.count-1)]
                                sid:spotifyID];
        if (match) return match;
        // A combined Encore label may be followed by duration or a second copy
        // of the same label from the nested accessibility view.
        if ([parts.firstObject rangeOfCharacterFromSet:
             [NSCharacterSet characterSetWithCharactersInString:@"•·‧∙⋅—–"]].location == NSNotFound) return nil;
    }

    // A single accessibility string may include commas inside the title.
    // Prefer a structural separator. Never assume a title alone identifies a song.
    NSString *only = parts.firstObject;
    // A dash can belong to the edition ("Song — Live • Artist").
    NSRange sep = [only rangeOfString:@"\\s*[•·‧∙⋅]\\s*" options:NSRegularExpressionSearch];
    if (sep.location == NSNotFound)
        sep = [only rangeOfString:@"\\s+[—–]\\s+" options:NSRegularExpressionSearch];
    if (sep.location != NSNotFound) {
        NSURL *match = [self rowTitle:[only substringToIndex:sep.location]
                            subtitles:@[[only substringFromIndex:NSMaxRange(sep)]] sid:spotifyID];
        if (match) return match;
    }
    if (parts.count > 1) return nil;
    NSURL *result = nil;
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < 6 && start < only.length; ++i) {
        NSRange comma = [only rangeOfString:@",\\s+" options:NSRegularExpressionSearch
                                      range:NSMakeRange(start, only.length-start)];
        if (comma.location == NSNotFound) break;
        start = NSMaxRange(comma);
        NSURL *candidate = [self rowTitle:[only substringToIndex:comma.location]
                                subtitles:@[[only substringFromIndex:start]] sid:spotifyID];
        if (!candidate) continue;
        if (result && ![result isEqual:candidate]) return nil;
        result = candidate;
    }
    return result;
}

- (NSURL *)rowTitle:(NSString *)title subtitles:(NSArray *)subtitles sid:(NSString *)spotifyID {
    NSMutableOrderedSet *artists = [NSMutableOrderedSet orderedSet];
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *line in subtitles) {
        for (NSString *group in [line componentsSeparatedByCharactersInSet:
                [NSCharacterSet characterSetWithCharactersInString:@"•·‧∙⋅"]]) {
            NSString *credit = [group stringByTrimmingCharactersInSet:space];
            if (EACExplicitPrefix(credit)) credit = [credit substringFromIndex:2];
            if (!credit.length) continue;
            if ([credit hasPrefix:@"Explicit, "]) credit = [credit substringFromIndex:10];
            if (artists.count == 0 && ([credit isEqual:@"Трек"] || [credit isEqual:@"Song"] ||
                                       [credit isEqual:@"Explicit"]) && ![group isEqual:line]) continue;
            if (credit.length) [artists addObject:credit];
            if (artists.count > 48) return nil;
        }
    }
    // Never infer a verified Spotify ID over a different ID supplied by a row.
    BOOL useRowNames = !text(spotifyID).length;
    return [self lookupTitle:title artists:artists.array useRowNames:useRowNames durationMS:0];
}
@end

BOOL EACPlayCount(NSString *value) {
    if (!text(value).length || value.length > 32) return NO;
    return [value rangeOfString:@"^[0-9]+(?:[.,'’ \\u00a0\\u202f][0-9]{3})*$"
                        options:NSRegularExpressionSearch].location != NSNotFound;
}

NSString *EACAlbumSubtitle(NSString *value) {
    if (!text(value).length || value.length > 512) return nil;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *s = [value stringByTrimmingCharactersInSet:rowControls()];
    s = [s stringByTrimmingCharactersInSet:space];
    if (EACExplicitPrefix(s)) s = [[s substringFromIndex:2] stringByTrimmingCharactersInSet:space];
    NSArray *parts = [s componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"·•∙⋅‧"]];
    NSString *kind = [[parts.firstObject stringByTrimmingCharactersInSet:space] lowercaseString];
    if (![@[@"album", @"альбом", @"ep", @"single", @"сингл", @"мини-альбом"] containsObject:kind]) return nil;
    return parts.count > 1 ? [[parts objectAtIndex:1] stringByTrimmingCharactersInSet:space] : @"";
}

NSString *EACAlbumID(NSString *value) {
    if (!text(value).length || value.length > 512 || ![value containsString:@"album"]) return nil;
    NSRange match = [value rangeOfString:@"(?:spotify:album:|open[.]spotify[.]com/(?:intl-[a-zA-Z-]+/)?album/)[a-zA-Z0-9]{22}(?![a-zA-Z0-9])"
                                 options:NSRegularExpressionSearch];
    return match.location == NSNotFound ? nil : [value substringWithRange:NSMakeRange(NSMaxRange(match) - 22, 22)];
}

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

// Bind the album link in the README to the corresponding manifest discs.
// A listing or cover alone is insufficient. importAlbums checks storage IDs.
NSArray *EACCommunityAlbums(NSString *readme, NSDictionary *manifest, BOOL html) {
    if (![manifest isKindOfClass:NSDictionary.class]) return @[];
    NSMutableDictionary *releases = [NSMutableDictionary dictionary];
    for (id source in array([manifest objectForKey:@"sources"])) {
        if (![source isKindOfClass:NSDictionary.class]) continue;
        id albums = [source objectForKey:@"albums"];
        if ([albums isKindOfClass:NSDictionary.class]) [releases addEntriesFromDictionary:albums];
    }
    if (!releases.count) return @[];
    NSRegularExpression *album = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/album/([0-9]+)\">([^<]+)</a>"
        : @"\\[([^|]{1,512}?)\\]\\(https://music[.]yandex[.]ru/album/([0-9]+)\\)");
    NSRegularExpression *artist = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/artist/[0-9]+\">([^<]+)</a>"
        : @"\\[([^|]{1,256}?)\\]\\(https://music[.]yandex[.]ru/artist/[0-9]+\\)");
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *line in [text(readme) componentsSeparatedByString:html ? @"</tr>" : @"\n"]) @autoreleasepool {
        if (line.length > 8192 || ![line containsString:@"ru/album/"]) continue;
        NSTextCheckingResult *hit = [album firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
        if (!hit) continue;
        NSString *key = [line substringWithRange:[hit rangeAtIndex:html ? 1 : 2]];
        id release = [releases objectForKey:key];
        if (![release isKindOfClass:NSDictionary.class]) continue;
        NSUInteger pos = NSMaxRange(hit.range);
        NSTextCheckingResult *name = [artist firstMatchInString:line options:0 range:NSMakeRange(pos, line.length-pos)];
        if (!name) continue;
        NSMutableArray *members = [NSMutableArray array];
        for (id disc in array([release objectForKey:@"volumes"])) {
            for (id track in array(disc)) {
                if (![track isKindOfClass:NSDictionary.class]) continue;
                id raw = [track objectForKey:@"id"];
                NSString *member = [raw isKindOfClass:NSNumber.class] ? [raw stringValue] : text(raw);
                if (EACValidTrackKey(member) && members.count < 512) [members addObject:member];
            }
        }
        if (members.count) [result addObject:@{@"members":members,
            @"title":[line substringWithRange:[hit rangeAtIndex:html ? 2 : 1]],
            @"artist":[line substringWithRange:[name rangeAtIndex:1]]}];
        [releases removeObjectForKey:key];
    }
    return result;
}

NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html, NSMutableDictionary *durations) {
    if (![manifest isKindOfClass:NSDictionary.class]) return @[];
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    NSMutableDictionary *links = [NSMutableDictionary dictionary];
    for (id group in array([manifest objectForKey:@"sources"])) {
        if (![group isKindOfClass:NSDictionary.class]) continue;
        id records = [group objectForKey:@"tracks"];
        if (![records isKindOfClass:NSDictionary.class]) records = nil;
        for (id store in array([group objectForKey:@"tracksStorages"])) @autoreleasepool {
            if (![store isKindOfClass:NSDictionary.class]) continue;
            NSString *pattern = text([store objectForKey:@"urlTemplate"]);
            if (pattern.length > 200 || ![pattern hasSuffix:@"/tracks/%%"]) continue;
            if (![pattern hasPrefix:@"https://"]) pattern = [@"https://" stringByAppendingString:pattern];
            if (!EACValidAudioLink(@"1", [pattern stringByReplacingOccurrencesOfString:@"%%" withString:@"1"])) continue;
            NSMutableArray *keys = [NSMutableArray arrayWithArray:array([store objectForKey:@"trackIds"])];
            id tracks = [store objectForKey:@"tracks"];
            if ([tracks isKindOfClass:NSDictionary.class]) [keys addObjectsFromArray:[tracks allKeys]];
            for (id item in keys) {
                id raw = [item isKindOfClass:NSDictionary.class] ? [item objectForKey:@"id"] : item;
                NSString *key = [raw isKindOfClass:NSNumber.class] ? [raw stringValue] : text(raw);
                if (!EACValidTrackKey(key) || [links objectForKey:key]) continue;
                [links setObject:[pattern stringByReplacingOccurrencesOfString:@"%%" withString:key] forKey:key];
                NSNumber *length = [item isKindOfClass:NSDictionary.class] ? [item objectForKey:@"durationMs"] : nil;
                if ([length isKindOfClass:NSNumber.class] && length.doubleValue >= 1000 && length.doubleValue < 86400000)
                    [durations setObject:length forKey:key];
                id record = [records objectForKey:key];
                if ([record isKindOfClass:NSDictionary.class]) [metadata setObject:record forKey:key];
            }
        }
    }
    NSRegularExpression *track = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/track/([0-9]+)\">([^<]+)</a>"
        : @"\\[((?:[^|]|\\\\[|]){1,512}?)\\]\\(https://music[.]yandex[.]ru/track/([0-9]+)\\)");
    NSRegularExpression *artist = regex(html
        ? @"href=\"https://music[.]yandex[.]ru/artist/[0-9]+\">([^<]+)</a>"
        : @"\\[((?:[^|]|\\\\[|]){1,256}?)\\]\\(https://music[.]yandex[.]ru/artist/[0-9]+\\)");
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *line in [text(readme) componentsSeparatedByString:html ? @"</tr>" : @"\n"]) @autoreleasepool {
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
    // list_v2 also includes recordings without Yandex web pages. Only use
    // metadata belonging to the same validated storage group as the ID.
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *key in [links.allKeys sortedArrayUsingSelector:@selector(compare:)]) @autoreleasepool {
        NSDictionary *record = [metadata objectForKey:key];
        NSString *title = [text([record objectForKey:@"title"]) stringByTrimmingCharactersInSet:space];
        if (!title.length || title.length > 512) continue;
        NSMutableArray *names = [NSMutableArray array];
        for (id artist in array([record objectForKey:@"artists"])) {
            id raw = [artist isKindOfClass:NSDictionary.class] ? [artist objectForKey:@"name"] : artist;
            NSString *name = [text(raw) stringByTrimmingCharactersInSet:space];
            if (name.length && name.length <= 512) [names addObject:name];
            if (names.count == 16) break;
        }
        if (names.count) [result addObject:@{@"id":key, @"url":[links objectForKey:key],
                                            @"t":title, @"a":names, @"fallback":@(YES)}];
    }
    return result;
}
