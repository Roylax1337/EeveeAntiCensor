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

static void checkRenamedTrack(void) {
    NSString *sid = @"4FC3B2ogUmH7TJVo9gHNZC", *key = @"123382745";
    NSArray *rows = @[row(key, @"в этои траве", @"серега пират"), row(@"2", @"Песня", @"Артист")];
    NSDictionary *pair = @{@"spotify_id":sid, @"yandex_id":key, @"status":@"verified_review",
                           @"spotify_title":@"в этой траве", @"artists":@[@"серега пират"]};
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:@[pair]];
    // Liked Songs on a fresh install: no URI, prior playback or saved names.
    NSArray *saved = @[@"В этой оу е", @"СЕРЕГА ПИРАТ"];
    NSURL *result = [c matchRow:nil lines:saved];
    assert([result.lastPathComponent isEqual:key]);
    assert(([[c matchRow:nil lines:@[@"В этой оу е", @"\ufffc E\u202fСерёга Пират"]] isEqual:result]));
    assert([[c matchRow:nil lines:@[@"В этой оу е, Explicit, СЕРЕГА ПИРАТ"]] isEqual:result]);
    assert([[c matchRow:nil lines:@[@"В этой траве • Серега Пират"]] isEqual:result]);
    assert([[c matchRow:sid lines:@[]] isEqual:result]);
    assert((![c matchRow:nil lines:@[@"В этой оу е", @"Другой"]]));
    assert((![c matchRow:nil lines:@[@"В этой оу е - Remix", @"СЕРЕГА ПИРАТ"]]));
    assert(![c matchRow:nil lines:@[@"В этой оу е"]]);
    assert(![c matchRow:unknown lines:saved]);
    assert(![c lookup:unknown title:saved.firstObject artists:@[saved.lastObject]]);
    assert(![c rememberRow:sid title:saved.firstObject artists:@[saved.lastObject]]);
    assert(!c.savedRowNames.count);
    for (NSArray *pairs in @[@[], @[@{@"spotify_id":sid, @"yandex_id":@"2", @"status":@"verified_review"}],
                              @[pair, @{@"spotify_id":sid, @"yandex_id":key, @"status":@"Не совпадает"}]]) {
        EACCatalog *other = [[EACCatalog alloc] initWithRows:rows matches:pairs];
        assert(![other matchRow:nil lines:saved]);
    }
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

static void checkAlternateSpellings(void) {
    NSString *sid = @"2zwC5ILW4sf0YX9oeb4xD1";
    NSArray *rows = @[row(@"117219738", @"каифоград", @"слава кпсс"),
                      row(@"2", @"Песня номер 1", @"Слава КПСС"),
                      row(@"3", @"Звездопад", @"Скриптонит"),
                      row(@"4", @"Салют", @"Кишлак")];
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:nil];
    NSURL *track = [c lookup:sid title:nil artists:nil];
    assert([track.lastPathComponent isEqual:@"117219738"]);
    assert([c useTransientSyncForID:sid source:track decodedSeconds:153.626]);
    assert(![c useTransientSyncForID:unknown source:track decodedSeconds:153.626]);
    assert(![c useTransientSyncForID:sid source:track decodedSeconds:154.6]);
    assert(![c useTransientSyncForID:sid source:[NSURL URLWithString:@"https://example.org/117219738"] decodedSeconds:153.6]);
    assert([[c matchRow:sid lines:@[]] isEqual:track]);
    assert([[[c displayNameForID:sid] objectForKey:@"artist"] isEqual:@"Slava KPSS"]);
    for (NSString *artist in @[@"Слава КПСС", @"Slava KPSS", @"SlavaKPSS", @"Слава К.П.С.С.",
                               @"Слава КПCС", @"Слава KПСС", @"Slavа KPSS"]) {
        assert([[c lookup:unknown title:@"Кайфоград" artists:@[artist]] isEqual:track]);
        assert(([[c matchRow:nil lines:@[@"Кайфоград", artist]] isEqual:track]));
    }
    assert([[c matchRow:nil lines:@[@"Кайфoград • Slava KPSS"]] isEqual:track]);
    assert([[c matchRow:nil lines:@[@"Кайфо-град • Slava KPSS"]] isEqual:track]);
    assert([c matchRow:nil lines:@[@"Песня номер 1 • Slava KPSS"]]);
    assert([c matchRow:nil lines:@[@"Звездопад • Skriptonit"]]);
    assert([c matchRow:nil lines:@[@"Салют • Kishlak"]]);
    assert(![c matchRow:nil lines:@[@"Кайфоград • Другой"]]);
    assert(![c lookup:unknown title:@"Кайфоград (Remix)" artists:@[@"Slava KPSS"]]);
    assert(![c lookup:unknown title:@"Кайфоград - Live" artists:@[@"Slava KPSS"]]);
    assert(![c lookup:unknown title:@"Кайфоград" artists:@[]]);
    assert(![c lookup:unknown title:@"Кайфогард" artists:@[@"Слава КПСС"] durationMS:153600]);
    assert(![c lookup:unknown title:@"Песня номер 2" artists:@[@"Slava KPSS"]]);
    assert(!c.savedRowNames.count);

    // Multiple recordings with the same spelling key cannot be selected by transliteration.
    NSArray *ambiguous = [rows arrayByAddingObject:row(@"5", @"Кайфо град", @"Слава КПСС")];
    c = [[EACCatalog alloc] initWithRows:ambiguous matches:nil];
    assert(![c lookup:unknown title:@"Кайфоград" artists:@[@"Slava KPSS"]]);
    assert([[c lookup:unknown title:@"Кайфоград" artists:@[@"Слава КПСС"]] isEqual:track]);
    NSArray *rejected = @[@{@"spotify_id":sid, @"spotify_title":@"Кайфоград", @"artists":@[@"Слава КПСС"],
                            @"yandex_id":@"117219738", @"status":@"Не совпадает"}];
    c = [[EACCatalog alloc] initWithRows:rows matches:rejected];
    assert(![c useTransientSyncForID:sid source:track decodedSeconds:153.6]);
    assert(![c lookup:sid title:@"Кайфоград" artists:@[@"Slava KPSS"]]);
    assert(![c matchRow:nil lines:@[@"Кайфо-град • Slava KPSS"]]);
    assert(![c matchRow:sid lines:@[]]);
    c = [[EACCatalog alloc] initWithRows:@[row(@"117219738", @"Unrelated", @"Other")] matches:nil];
    assert(![c lookup:sid title:nil artists:nil]);
}

static void checkTypos(void) {
    NSArray *rows = @[row(@"1", @"Кайфоград", @"Исполнитель"), row(@"2", @"Волна", @"Артист"),
                      row(@"3", @"Планета 1", @"Артист")];
    NSDictionary *time = @{@"1":@153600, @"2":@153600, @"3":@153600};
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:nil durations:time];
    NSArray *artist = @[@"Исполнитель"];
    for (NSString *title in @[@"Кайфогард", @"Кайфограт", @"Кайфград", @"Кайфограад"]) {
        assert([[[c lookup:unknown title:title artists:artist durationMS:153800] lastPathComponent] isEqual:@"1"]);
        assert(![c lookup:unknown title:title artists:artist durationMS:156000]);
        assert(![c lookup:unknown title:title artists:artist]);
        assert(![c lookup:unknown title:title artists:@[@"Другой"] durationMS:153600]);
        assert(![c lookup:unknown title:title artists:@[@"Исполнитль"] durationMS:153600]);
    }
    assert([c lookup:unknown title:@"Кайфоград" artists:@[@"Исполнитль"] durationMS:153500]);
    assert(![c lookup:unknown title:@"Планета 2" artists:@[@"Артист"] durationMS:153600]);
    assert(![c lookup:unknown title:@"Волны" artists:@[@"Артист"] durationMS:153600]);
    assert(![c lookup:unknown title:@"Кайфграт" artists:artist durationMS:153600]);
    assert(![c lookup:unknown title:@"Кайфоград (Live)" artists:artist durationMS:153600]);
    assert([c observeTrack:unknown title:@"Кайфогард" artists:artist durationMS:153600]);
    assert([[[c matchRow:unknown lines:@[]] lastPathComponent] isEqual:@"1"]);
    assert(![c lookup:unknown title:nil artists:nil]);
    c = [[EACCatalog alloc] initWithRows:[rows arrayByAddingObject:row(@"4", @"Кайфограх", @"Исполнитель")]
                                matches:nil durations:time];
    assert(![c lookup:unknown title:@"Кайфограт" artists:artist durationMS:153600]);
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

static void checkReleaseRows(void) {
    assert(EACPlayCount(@"3.876.413") && EACPlayCount(@"118,509") && EACPlayCount(@"2 033 920"));
    assert(!EACPlayCount(@"3:41") && !EACPlayCount(@"12.34") && !EACPlayCount(@"163ONMYNECK"));
    assert([EACAlbumSubtitle(@"Album · Slava KPSS") isEqual:@"Slava KPSS"]);
    assert([EACAlbumSubtitle(@"Альбом • Слава КПСС") isEqual:@"Слава КПСС"]);
    assert(!EACAlbumSubtitle(@"Playlist • Slava KPSS"));
    assert(!EACAlbumID(@"spotify:track:1111111111111111111111"));
    assert([EACAlbumID(@"spotify:album:1111111111111111111111") isEqual:known]);
    EACCatalog *c = [[EACCatalog alloc] initWithRows:@[row(@"7", @"Тест", @"Слава КПСС")] matches:nil];
    assert(![c hasAlbum:nil title:@"Тест" artist:@"Slava KPSS"]);
    NSString *md = @"| [Альбом](https://music.yandex.ru/album/19) | [Слава КПСС](https://music.yandex.ru/artist/123) |";
    NSString *html = @"<a href=\"https://music.yandex.ru/album/19\">Альбом</a><a href=\"https://music.yandex.ru/artist/123\">Слава КПСС</a></tr>";
    NSDictionary *manifest = @{@"sources":@[@{@"albums":@{@"19":@{@"volumes":@[@[@{@"id":@"8"}], @[@{@"id":@7}]]}}}]};
    NSArray *albums = EACCommunityAlbums(md, manifest, NO);
    assert(albums.count == 1 && [albums isEqual:EACCommunityAlbums(html, manifest, YES)]);
    [c importAlbums:albums];
    assert([c hasAlbum:nil title:@"Альбом" artist:@"Slava KPSS"]);
    assert(![c hasAlbum:nil title:@"Альбом" artist:@"Другой"]);
    assert([c rememberAlbum:known title:@"Альбом" artist:@"Слава КПСС"]);
    assert([c hasAlbum:known title:nil artist:nil]);
    assert(![c hasAlbum:unknown title:@"Альбом" artist:@"Slava KPSS"]);
    EACCatalog *removed = [[EACCatalog alloc] initWithRows:@[] matches:nil];
    [removed importAlbums:albums];
    assert(![removed hasAlbum:nil title:@"Альбом" artist:@"Slava KPSS"]);
    EACCatalog *example = [[EACCatalog alloc] initWithRows:@[row(@"107970516", @"Пачка", @"Слава КПСС")] matches:nil];
    assert([example hasAlbum:nil title:@"Ангельское True" artist:@"Slava KPSS"]);
}

static void checkJointCredits(void) {
    NSMutableDictionary *song = [row(@"48592062", @"Цепи", @"Скриптонит") mutableCopy];
    [song setObject:@[@"Скриптонит", @"104"] forKey:@"a"];
    EACCatalog *c = [[EACCatalog alloc] initWithRows:@[song] matches:nil durations:@{@"48592062":@207206}];
    NSURL *url = [c lookup:unknown title:@"Цепи" artists:@[@"Скриптонит"]];
    assert([url.lastPathComponent isEqual:@"48592062"]);
    for (NSString *credit in @[@"Skryptonite", @"Skriptonit", @"Scriptonite", @"Skryptonite,104",
                               @"Skryptonite, 104", @"Skryptonite & 104", @"Skryptonite feat. 104",
                               @"Skryptonite;104", @"Skryptonite、104"]) {
        assert([[c lookup:unknown title:@"Цепи" artists:@[credit] durationMS:207000] isEqual:url]);
        assert(([[c matchRow:nil lines:@[@"Цепи", credit]] isEqual:url]));
    }
    assert(![c lookup:unknown title:@"Цепи" artists:@[@"Other, 104"]]);
    assert(![c matchRow:nil lines:@[@"Цепи • Other, 104"]]);
    assert([[c lookup:unknown title:@"Цепи" artists:@[@"104, Skryptonite"]] isEqual:url]);
    NSDictionary *shortInfo = @{@"title":@"Цепи", @"artists":@[@"Skryptonite"], @"durationMS":@207000};
    NSDictionary *queueInfo = @{@"title":@"Цепи", @"artists":@[@"Скриптонит", @"104"]};
    NSDictionary *supplemented = EACTrackInfo(known, shortInfo, known, queueInfo);
    assert([[supplemented objectForKey:@"artists"] count] == 2);
    assert([[supplemented objectForKey:@"durationMS"] isEqual:@207000]);
    assert(EACTrackInfo(known, shortInfo, unknown, queueInfo) == shortInfo);
    assert(EACTrackInfo(known, nil, known, queueInfo) == queueInfo);
    assert(!EACTrackInfo(known, nil, unknown, queueInfo));
    NSDictionary *different = @{@"title":@"Цепи", @"artists":@[@"Other", @"104"]};
    assert(EACTrackInfo(known, shortInfo, known, different) == shortInfo);
    NSDictionary *otherVersion = @{@"title":@"Цепи (Live)", @"artists":@[@"Skryptonite", @"104"]};
    assert(EACTrackInfo(known, shortInfo, known, otherVersion) == shortInfo);
    assert(![c lookup:unknown title:@"Цепи" artists:@[@"Gruppa Skryptonite"]]);
    assert(![c lookup:unknown title:@"Цепи (Live)" artists:@[@"Skryptonite"]]);
    assert(![c lookup:unknown title:@"Цепи" artists:@[@"Skryptonite"] durationMS:221000]);
    assert([c recordPlayback:unknown source:url]);
    assert([c matchRow:unknown lines:@[]]);
    assert([c recordPlayback:unknown source:nil]);
    assert(![c matchRow:unknown lines:@[@"Цепи • Skryptonite, 104"]]);
    assert([c matchRow:known lines:@[@"Цепи • Skryptonite, 104"]]);
    assert([c recordPlayback:unknown source:url]);
    assert([c matchRow:unknown lines:@[]]);

    NSMutableDictionary *guest = [row(@"2", @"Песня", @"Гость") mutableCopy];
    [guest setObject:@[@"Гость", @"Артист"] forKey:@"a"];
    c = [[EACCatalog alloc] initWithRows:@[row(@"1", @"Песня", @"Артист"), guest] matches:nil];
    assert([[[c lookup:unknown title:@"Песня" artists:@[@"Артист"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c matchRow:nil lines:@[@"Песня, Explicit, Артист"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c lookup:unknown title:@"Песня" artists:@[@"Гость,Артист"]] lastPathComponent] isEqual:@"2"]);
    c = [[EACCatalog alloc] initWithRows:@[row(@"1", @"Песня", @"A & B"), row(@"2", @"Песня", @"A")] matches:nil];
    assert([[[c lookup:unknown title:@"Песня" artists:@[@"A & B"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c matchRow:nil lines:@[@"Песня • A & B"]] lastPathComponent] isEqual:@"1"]);
}

static void checkDesktopEditions(void) {
    NSMutableDictionary *slow = [row(@"2", @"Ангел", @"Юпи") mutableCopy];
    [slow setObject:@[@"slowed"] forKey:@"v"];
    NSMutableDictionary *fast = [row(@"3", @"Ангел", @"Юпи") mutableCopy];
    [fast setObject:@[@"sped up"] forKey:@"v"];
    NSArray *rows = @[row(@"1", @"Ангел", @"Юпи"), slow, fast];
    NSDictionary *pair = @{@"spotify_id":known, @"yandex_id":@"2", @"status":@"verified_review",
                           @"spotify_title":@"Ангел", @"artists":@[@"Юпи"]};
    EACCatalog *c = [[EACCatalog alloc] initWithRows:rows matches:@[pair]];
    assert([[[c lookup:known title:@"Ангел" artists:@[@"Юпи"]] lastPathComponent] isEqual:@"2"]);
    assert([[[c lookup:unknown title:@"Ангел" artists:@[@"Юпи"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c matchRow:nil lines:@[@"Ангел • Юпи"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c lookup:unknown title:@"Ангел (Slowed)" artists:@[@"Юпи"]] lastPathComponent] isEqual:@"2"]);
    assert([[[c matchRow:nil lines:@[@"Ангел - Sped Up • Юпи"]] lastPathComponent] isEqual:@"3"]);
    assert(![c lookup:unknown title:@"Ангел (Remix)" artists:@[@"Юпи"]]);
    assert(![c lookup:unknown title:@"Ангел (feat. Band Remix)" artists:@[@"Юпи"]]);
    assert([[[c lookup:unknown title:@"Ангел (feat. Guest) - Slowed" artists:@[@"Юпи"]] lastPathComponent] isEqual:@"2"]);
    assert([[[c lookup:unknown title:@"Ангел (Slowed) [ft. Guest]" artists:@[@"Юпи"]] lastPathComponent] isEqual:@"2"]);
    assert(![c matchRow:nil lines:@[@"Ангел — Live • Юпи"]]);
    assert([[[c matchRow:nil lines:@[@"Ангел — Slowed • Юпи"]] lastPathComponent] isEqual:@"2"]);
    c = [[EACCatalog alloc] initWithRows:@[slow] matches:nil];
    assert(![c lookup:unknown title:@"Ангел" artists:@[@"Юпи"]]);
    assert(![c lookup:unknown title:@"Ан*л" artists:@[@"Юпи"]]);
    assert(![c matchRow:nil lines:@[@"Ангел • Юпи"]]);
    for (NSString *marker in @[@"remix", @"acoustic", @"instrumental", @"radio edit", @"demo",
                                @"live", @"remaster", @"karaoke", @"cover", @"extended", @"edit"]) {
        NSMutableDictionary *version = [row(@"42", @"Song", @"Artist") mutableCopy];
        [version setObject:@[marker] forKey:@"v"];
        c = [[EACCatalog alloc] initWithRows:@[version] matches:nil];
        assert(![c lookup:unknown title:@"Song" artists:@[@"Artist"]]);
        NSString *title = [NSString stringWithFormat:@"Song - %@", marker];
        assert([c lookup:unknown title:title artists:@[@"Artist"]]);
        assert(([c matchRow:nil lines:@[title, @"Artist"]]));
    }
    NSDictionary *piano = @{@"spotify_id":known, @"yandex_id":@"2", @"status":@"verified_review",
                            @"spotify_title":@"Song - Piano", @"artists":@[@"Artist"]};
    c = [[EACCatalog alloc] initWithRows:@[row(@"1", @"Song", @"Artist"), row(@"2", @"Song", @"Artist")]
                                matches:@[piano]];
    assert([[[c lookup:unknown title:@"Song" artists:@[@"Artist"]] lastPathComponent] isEqual:@"1"]);
    assert([[[c lookup:unknown title:@"Song (Piano)" artists:@[@"Artist"]] lastPathComponent] isEqual:@"2"]);
    NSDictionary *conflict = @{@"spotify_id":known, @"yandex_id":@"1", @"status":@"verified_review"};
    c = [[EACCatalog alloc] initWithRows:rows matches:@[pair, conflict]];
    assert(![c lookup:known title:@"Ангел" artists:@[@"Юпи"]]);
    assert(![c matchRow:known lines:@[@"Ангел • Юпи"]]);
}

int main(void) {
    @autoreleasepool {
        checkLookup();
        checkJointCredits();
        checkDesktopEditions();
        checkReleaseRows();
        checkReviewedVersions();
        checkTrackRow();
        checkRenamedTrack();
        checkLearnedNames();
        checkFeed();
        checkAlbumTracks();
        checkCompactRows();
        checkDuplicates();
        checkAlternateSpellings();
        checkTypos();
        puts("Catalog lookup, ambiguity, source formats and URL checks passed");
    }
}
