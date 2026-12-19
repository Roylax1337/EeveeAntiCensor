#import "EACCatalog.h"
#include <assert.h>
#include <stdio.h>

static NSString *const unknown = @"0000000000000000000000";
static NSString *const known = @"1111111111111111111111";

static NSDictionary *row(NSString *key, NSString *name, NSString *artist) {
    return @{@"id":key, @"t":name, @"a":@[artist],
             @"url":[@"https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/tracks/"
                     stringByAppendingString:key]};
}

static void checkLookup(void) {
    NSArray *rows = @[row(@"1", @"Зелёный лёд", @"Артист"),
                      row(@"2", @"Песня", @"Группа"),
                      row(@"3", @"Песня", @"Группа"),
                      row(@"4", @"Песня", @"Другой"),
                      row(@"5", @"A & B", @"ONE"),
                      @{@"id":@"6", @"url":@"https://example.org/tracks/6",
                        @"t":@"Wrong", @"a":@[@"Artist"]}, NSNull.null];
    NSArray *matches = @[@{@"spotify_id":known, @"yandex_id":@"3", @"status":@"verified_review"},
                         @{@"spotify_id":unknown, @"yandex_id":@"3", @"status":@"unverified"}];
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:matches];
    assert(c.count == 5 && c.pairCount == 1);
    assert([[[c lookup:known title:@"A B" artists:@[@"ONE"]] lastPathComponent] isEqual:@"3"]);
    assert([[[c lookup:known title:nil artists:nil] lastPathComponent] isEqual:@"3"]);
    assert([[[c lookup:unknown title:@"ЗЕЛЕНЫЙ-ЛЕД!" artists:@[@"артист"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c lookup:unknown title:@"Зел*** лед" artists:@[@"артист"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c lookup:unknown title:@"A &amp; B" artists:@[@"one"]] lastPathComponent] isEqual:@"5"]);
    assert([[[c lookup:unknown title:@"Песня" artists:@[@"Другой"]] lastPathComponent] isEqual:@"4"]);
    assert(![c lookup:unknown title:@"Песня" artists:@[@"Группа"]]);
    assert(![c lookup:unknown title:@"П*я" artists:@[@"Группа"]]);
    assert(![c lookup:unknown title:@"***" artists:@[@"Другой"]]);
    assert(![c lookup:unknown title:@"Песня" artists:@[]]);
    assert(![c lookup:unknown title:@"Песня" artists:@[@"Чужой"]]);
    assert(![c lookup:unknown title:@"Wrong" artists:@[@"Artist"]]);
    assert([c matchRow:known lines:@[]]);
    assert(([c matchRow:nil lines:@[@"Зелёный лёд", @"E", @"Трек • Ещё, Артист"]]));
    assert(([c matchRow:nil lines:@[@"П*я", @"Song • Другой"]]));
    assert([c matchRow:nil lines:@[@"Песня, Другой"]]);
    assert([c matchRow:nil lines:@[@"Песня\nТрек · Другой"]]);
    assert([c matchRow:nil lines:@[@"Песня • Другой"]]);
    assert(![c matchRow:nil lines:@[@"Песня • Группа"]]);
    assert((![c matchRow:nil lines:@[@"Песня", @"Группа"]]));
    assert((![c matchRow:nil lines:@[@"Песня", @"Song • Кто-то"]]));
    assert(![c matchRow:nil lines:@[@"Песня"]]);
    assert([[EACRowID(@"spotify:track:1111111111111111111111") description] isEqual:known]);
    assert([EACRowID(@"https://open.spotify.com/track/1111111111111111111111?si=x") isEqual:known]);
    assert([EACRowID(@"https://open.spotify.com/intl-ru/track/1111111111111111111111") isEqual:known]);
    assert(!EACRowID(@"spotify:track:11111111111111111111112"));
    assert(!EACRowID(@"spotify:album:1111111111111111111111"));
    assert(![c lookup:nil title:@"Песня" artists:@[@"Другой"]]);
}

static void checkReviewedVersions(void) {
    NSArray *pairs = @[
        @{@"spotify_id":unknown, @"yandex_id":@"1", @"status":@"Не совпадает",
          @"spotify_title":@"Song", @"artists":@[@"Artist"]},
        @{@"spotify_id":known, @"yandex_id":@"1", @"status":@"Подтверждено",
          @"spotify_title":@"Song - Remix", @"artists":@[@"Artist"]},
        @{@"spotify_id":unknown, @"yandex_id":@"1", @"status":@"verified_review"}
    ];
    EACCatalog *c = [[EACCatalog alloc] initWithRows:@[row(@"1", @"Song", @"Artist")] matches:pairs];
    assert(c.pairCount == 1);
    assert([[[c displayNameForID:known] objectForKey:@"title"] isEqual:@"Song - Remix"]);
    assert([[[c displayNameForID:known] objectForKey:@"artist"] isEqual:@"Artist"]);
    assert(![c displayNameForID:unknown]);
    assert(![c lookup:unknown title:@"Song" artists:@[@"Artist"]]);
    assert(![c matchRow:unknown lines:@[@"Song - Remix • Artist"]]);
    assert(![c observeTrack:unknown title:@"Song" artists:@[@"Artist"] durationMS:0]);
    assert(![c matchRow:nil lines:@[@"Song • Artist"]]);
    assert([[[c lookup:known title:nil artists:nil] lastPathComponent] isEqual:@"1"]);
    assert([c matchRow:nil lines:@[@"Song - Remix • Artist"]]);
}

static void checkTrackRow(void) {
    NSString *sid = @"18PfjGbeWbadWdC7djNxgM";
    EACCatalog *catalog = [[EACCatalog alloc] initWithRows:@[row(@"30212997", @"трэп хата", @"yanix")]
        matches:@[@{@"spotify_id":sid, @"yandex_id":@"30212997", @"status":@"verified_review"}]];
    NSURL *track = [catalog lookup:sid title:nil artists:nil];
    assert(track && [[catalog matchRow:sid lines:@[]] isEqual:track]);
    // The Spotify title is shorter than both upstream manifests.
    assert(([[catalog matchRow:nil lines:@[@"Хата", @"E Yanix, ATL"]] isEqual:track]));
    assert([[catalog matchRow:nil lines:@[@"Хата • Yanix, ATL"]] isEqual:track]);
    assert((![catalog matchRow:nil lines:@[@"Хата", @"Другой"]]));
    assert((![catalog matchRow:unknown lines:@[@"Хата", @"Yanix"]]));
    assert(![catalog matchRow:nil lines:@[@"Хата"]]);
    assert(![catalog lookup:unknown title:@"Хата" artists:@[@"Yanix"]]);
    assert(!catalog.savedRowNames.count);
    assert([[catalog matchRow:nil lines:@[@"Трэп Хата • Yanix, ATL"]] isEqual:track]);
    assert(([[catalog matchRow:nil lines:@[@"Трэп Хата", @"Yanix ∙ ATL"]] isEqual:track]));
    assert([[catalog matchRow:nil lines:@[@"Трэп Хата\nE\nYanix,\u00a0ATL"]] isEqual:track]);
    assert(([[catalog matchRow:nil lines:@[@"Трэп Хата (feat. ATL)", @"Yanix"]] isEqual:track]));
    assert((![catalog matchRow:nil lines:@[@"Трэп Хата (Live)", @"Yanix"]]));
    assert((![catalog matchRow:nil lines:@[@"Трэп Хата", @"Другой"]]));
}

static void checkLearnedNames(void) {
    NSArray *rows = @[row(@"10", @"Catalog name", @"Artist"), row(@"11", @"Conflict", @"Artist")];
    NSArray *pairs = @[@{@"spotify_id":known, @"yandex_id":@"10", @"status":@"verified_review",
                         @"spotify_title":@"Spotify name", @"artists":@[@"Artist"]}];
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:pairs];
    NSURL *track = [c lookup:known title:nil artists:nil];
    NSArray *lines = @[@"New name", @"Artist"];
    assert([[c matchRow:nil lines:@[@"Spotify name, Artist"]] isEqual:track]);
    assert(![c matchRow:nil lines:lines]);
    assert(![c rememberRow:unknown title:@"New name" artists:@[@"Artist"]]);
    assert(![c rememberRow:known title:@"Catalog name" artists:@[@"Artist"]]);
    assert(![c rememberRow:known title:@"New name" artists:@[]]);
    assert([c rememberRow:known title:@"New name" artists:@[@"Artist"]]);
    assert(![c rememberRow:known title:@"NEW NAME" artists:@[@"artist"]]);
    assert([[c matchRow:nil lines:lines] isEqual:track]);
    assert(![c lookup:unknown title:@"New name" artists:@[@"Artist"]]);
    NSDictionary *saved = c.savedRowNames;
    assert(saved.count == 1);
    EACCatalog *restart = [[EACCatalog alloc] initWithRows:rows matches:pairs];
    [restart restoreRowNames:saved];
    assert([[restart matchRow:nil lines:lines] isEqual:track]);
    EACCatalog *changed = [[EACCatalog alloc] initWithRows:rows
        matches:@[@{@"spotify_id":known, @"yandex_id":@"11", @"status":@"verified_review"}]];
    [changed restoreRowNames:saved];
    assert(![changed matchRow:nil lines:lines]);
    assert([c rememberRow:known title:@"Conflict" artists:@[@"Artist"]]);
    assert(![c matchRow:nil lines:@[@"Conflict, Artist"]]);
    assert([[c matchRow:known lines:@[@"Conflict, Artist"]] isEqual:track]);
}

static void checkCompactRows(void) {
    EACCatalog *c = [[EACCatalog alloc] initWithRows:@[row(@"1", @"Лёд", @"Артист")] matches:@[]];
    assert(![c matchRow:unknown lines:@[@"Лёд"]]);
    assert(![c observeTrack:nil title:@"Лёд" artists:@[@"Артист"] durationMS:0]);
    assert(![c observeTrack:unknown title:@"Лёд" artists:@[@"Другой"] durationMS:0]);
    assert([c observeTrack:unknown title:@"Лёд" artists:@[@"Артист"] durationMS:0]);
    assert(![c observeTrack:unknown title:@"Лёд" artists:@[@"Артист"] durationMS:0]);
    assert([c matchRow:unknown lines:@[@"Лёд"]]);
    assert(![c matchRow:known lines:@[@"Лёд"]]);
    assert(![c lookup:unknown title:nil artists:nil]);
    assert(!c.savedRowNames.count && !c.pairCount);
    assert([c matchRow:nil lines:@[@"Лёд, Трек • Артист"]]);
    assert(([c matchRow:nil lines:@[@"Лёд • Артист", @"3:20"]]));
    assert([c lookup:unknown title:@"Лёд (feat. Другой)" artists:@[@"Артист"]]);
    assert([c lookup:unknown title:@"Лёд" artists:@[@"Артист, Другой"]]);
    assert(![c lookup:unknown title:@"Лёд (Live)" artists:@[@"Артист"]]);
    assert(![c lookup:unknown title:@"Лёд (Remix) (feat. Другой)" artists:@[@"Артист"]]);
    assert([c matchRow:nil lines:@[@"Лёд — E\u202fАртист"]]);
    assert(![c matchRow:nil lines:@[@"Лёд (Remix) • Артист"]]);
    assert(![c matchRow:nil lines:@[@"Лёд • Другой"]]);
}

static void checkAlbumTracks(void) {
    NSString *key = @"600000001000021";
    NSString *link = @"raw.githubusercontent.com/fcensor-data/FkCensorData_23/refs/heads/main/tracks/%%";
    NSDictionary *song = @{@"title":@"Song", @"artists":@[@{@"name":@"Artist"}]};
    NSDictionary *records = @{key:song, @"6000000010000210":song, @"10":song, @"11":song, @"12":song,
                              @"13":@{@"title":@"Bad", @"artists":@[NSNull.null]}, @"14":song};
    NSDictionary *store = @{@"urlTemplate":link, @"trackIds":@[@{@"id":@600000001000021}, @"6000000010000210", @13]};
    NSDictionary *source = @{@"tracks":records, @"tracksStorages":@[store,
        @{@"urlTemplate":@"https://example.org/tracks/%%", @"trackIds":@[@10]}]};
    NSDictionary *other = @{@"tracksStorages":@[@{@"urlTemplate":link, @"trackIds":@[@11]}]};
    NSArray *rows = EACCommunityRows(nil, @{@"sources":@[source, other]}, NO, nil);
    assert(rows.count == 1 && [[[rows firstObject] objectForKey:@"id"] isEqual:key]);
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:nil];
    assert([[[c lookup:unknown title:@"Song" artists:@[@"Artist"]] lastPathComponent] isEqual:key]);
    assert([c matchRow:nil lines:@[@"Song • Artist"]]);
    assert(![c lookup:unknown title:@"Song" artists:@[@"Someone else"]]);
    assert(![c lookup:unknown title:@"Song - remix" artists:@[@"Artist"]]);
    assert(![c lookup:unknown title:@"Song" artists:@[]]);
    c = [[EACCatalog alloc] initWithRows:[rows arrayByAddingObject:row(@"1", @"Song", @"Artist")] matches:nil];
    assert([[[c lookup:unknown title:@"Song" artists:@[@"Artist"]] lastPathComponent] isEqual:@"1"]);
    NSDictionary *duplicate = @{@"tracks":records, @"tracksStorages":@[@{@"urlTemplate":link, @"trackIds":@[@12, @14]}]};
    rows = EACCommunityRows(@"", @{@"sources":@[duplicate]}, NO, nil);
    assert(rows.count == 2);
    c = [[EACCatalog alloc] initWithRows:rows matches:nil];
    assert(![c lookup:unknown title:@"Song" artists:@[@"Artist"]]);
    assert(![c matchRow:nil lines:@[@"Song • Artist"]]);
}

static void checkDuplicates(void) {
    NSMutableDictionary *duet = [row(@"2", @"Song", @"Band") mutableCopy];
    [duet setObject:@[@"Band", @"Guest"] forKey:@"a"];
    NSArray *rows = @[row(@"1", @"Song", @"Band"), duet];
    NSDictionary *lengths = @{@"1":@135997, @"2":@143491};
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:nil durations:lengths];
    NSArray *band = @[@"Band"], *both = @[@"Band", @"Guest"];
    assert(![c lookup:unknown title:@"Song" artists:band]);
    assert([[[c lookup:unknown title:@"Song" artists:both] lastPathComponent] isEqual:@"2"]);
    assert([[[c lookup:unknown title:@"Song" artists:band durationMS:136300] lastPathComponent] isEqual:@"1"]);
    assert(![c lookup:unknown title:@"Song" artists:both durationMS:136300]);
    assert(![c lookup:unknown title:@"Song" artists:band durationMS:138000]);
    assert(![c lookup:unknown title:@"Song" artists:@[@"Unrelated"] durationMS:135997]);
    assert([c observeTrack:unknown title:@"Song" artists:band durationMS:143000]);
    assert([[[c matchRow:unknown lines:@[]] lastPathComponent] isEqual:@"2"]);
    for (NSDictionary *ambiguous in @[@{@"1":@136000}, @{@"1":@136000, @"2":@136100},
                                      @{@"1":@136000, @"2":@138500}]) {
        c = [[EACCatalog alloc] initWithRows:rows matches:nil durations:ambiguous];
        assert(![c lookup:unknown title:@"Song" artists:band durationMS:136000]);
    }
}

static void checkFeed(void) {
    NSString *markdown = @"| [Нежная](https://music.yandex.ru/track/12) | [Исполнитель](https://music.yandex.ru/artist/123) |";
    NSString *html = @"<tr><td><a href=\"https://music.yandex.ru/track/12\">Нежная</a></td>"
                       "<td><a href=\"https://music.yandex.ru/artist/123\">Исполнитель</a></td></tr>";
    NSMutableDictionary *store = [NSMutableDictionary dictionaryWithDictionary:@{
        @"trackIds":@[@{@"id":@12}], @"urlTemplate":@"raw.githubusercontent.com/fcensor-data/FkCensorData_23/refs/heads/main/tracks/%%"}];
    NSDictionary *manifest = @{@"sources":@[@{@"tracksStorages":@[store]}]};
    NSArray *rows = EACCommunityRows(markdown, manifest, NO, nil);
    assert(rows.count == 1 && [rows isEqual:EACCommunityRows(html, manifest, YES, nil)]);
    NSString *escaped = [markdown stringByReplacingOccurrencesOfString:@"Нежная" withString:@"A\\|B"];
    assert(EACCommunityRows(escaped, manifest, NO, nil).count == 1);
    [store setObject:@[@13] forKey:@"trackIds"];
    assert(!EACCommunityRows(markdown, manifest, NO, nil).count);
    [store setObject:@{@"12":@{}} forKey:@"tracks"];
    assert(EACCommunityRows(markdown, manifest, NO, nil).count == 1);
    [store setObject:@"raw.githubusercontent.com/other/data/refs/heads/main/tracks/%%" forKey:@"urlTemplate"];
    assert(!EACCommunityRows(markdown, manifest, NO, nil).count);
    assert(!EACCommunityRows(markdown, nil, NO, nil).count);
}

int main(void) {
    @autoreleasepool {
        checkLookup();
        checkReviewedVersions();
        checkTrackRow();
        checkLearnedNames();
        checkFeed();
        checkAlbumTracks();
        checkCompactRows();
        checkDuplicates();
        puts("Catalog lookup, ambiguity, source formats and URL checks passed");
    }
}
