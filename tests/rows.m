// Exercise presentation variants using a local snapshot, without fetching audio.
#import "EACCatalog.h"
#include <stdio.h>
#include <string.h>

static id readJSON(NSString *file) {
    NSData *data = [NSData dataWithContentsOfFile:file];
    if (data.length >= 3 && !memcmp(data.bytes, "\xef\xbb\xbf", 3))
        data = [data subdataWithRange:NSMakeRange(3, data.length - 3)];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3 && argc != 4) {
            fprintf(stderr, "Usage: rows merged.json spotify-matches.json [community-directory]\n");
            return 2;
        }
        NSArray *primary = readJSON([NSString stringWithUTF8String:argv[1]]);
        NSArray *matches = readJSON([NSString stringWithUTF8String:argv[2]]);
        if (![primary isKindOfClass:NSArray.class] || ![matches isKindOfClass:NSArray.class] ||
            !primary.count || !matches.count) return 2;
        NSMutableArray *rows = [primary mutableCopy];
        NSMutableArray *releases = [NSMutableArray array];
        NSMutableDictionary *durations = [NSMutableDictionary dictionary];
        if (argc == 4) {
            NSString *dir = [NSString stringWithUTF8String:argv[3]];
            NSMutableSet *ids = [NSMutableSet setWithArray:[primary valueForKey:@"id"]];
            for (NSString *owner in @[@"Hazzz895", @"fcensor-data"]) {
                NSString *base = [dir stringByAppendingPathComponent:owner];
                NSString *readme = [NSString stringWithContentsOfFile:[base stringByAppendingString:@"-README.md"]
                                                             encoding:NSUTF8StringEncoding error:NULL];
                id manifest = readJSON([base stringByAppendingString:@"-list_v2.json"]);
                [releases addObjectsFromArray:EACCommunityAlbums(readme, manifest, [owner isEqual:@"Hazzz895"])];
                NSArray *feed = EACCommunityRows(readme, manifest, [owner isEqual:@"Hazzz895"], durations);
                if (!readme || !feed.count) return 2;
                NSUInteger start = rows.count;
                for (NSDictionary *row in feed) {
                    if ([ids containsObject:[row objectForKey:@"id"]]) continue;
                    [ids addObject:[row objectForKey:@"id"]];
                    [rows addObject:row];
                }
                printf("%s: %lu records (%lu added)\n", owner.UTF8String, (unsigned long)feed.count,
                       (unsigned long)(rows.count - start));
            }
        }
        EACCatalog *index = [[EACCatalog alloc] initWithRows:rows matches:matches durations:durations];
        [index importAlbums:releases];
        NSUInteger marked = 0;
        for (NSDictionary *release in releases)
            if ([index hasAlbum:nil title:[release objectForKey:@"title"] artist:[release objectForKey:@"artist"]]) marked++;
        printf("Album rows with catalog members: %lu/%lu\n", (unsigned long)marked, (unsigned long)releases.count);
        if (index.count != rows.count) return 1;
        printf("Catalog: %lu records, %lu direct IDs\n", (unsigned long)index.count, (unsigned long)index.pairCount);
        EACCatalog *before = [[EACCatalog alloc] initWithRows:primary matches:matches];
        unsigned count = 0, timed = 0, misses = 0, wrong = 0, tests = 0, slava = 0, bilingual = 0;
        for (NSDictionary *row in rows) @autoreleasepool {
            NSString *title = [row objectForKey:@"t"];
            NSArray *artists = [row objectForKey:@"a"];
            if ([artists containsObject:@"слава кпсс"]) {
                slava++;
                NSURL *latin = [index lookup:@"0000000000000000000000" title:title artists:@[@"Slava KPSS"]];
                NSURL *rowURL = [index matchRow:nil lines:@[title, @"Slava KPSS"]];
                NSURL *russian = [index lookup:@"0000000000000000000000" title:title artists:@[@"Слава КПСС"]];
                if (russian ? (![russian isEqual:latin] || ![russian isEqual:rowURL]) : (latin || rowURL)) {
                    fprintf(stderr, "Different result for Slava KPSS on %s\n", title.UTF8String);
                    return 1;
                }
                if ([latin.lastPathComponent isEqual:[row objectForKey:@"id"]]) bilingual++;
            }
            NSURL *ref = [index lookup:@"0000000000000000000000" title:title artists:artists];
            NSURL *original = [before lookup:@"0000000000000000000000" title:title artists:artists];
            if (original && ![original isEqual:ref]) {
                fprintf(stderr, "Changed existing match for %s\n", title.UTF8String);
                return 1;
            }
            // Only count recordings unambiguously selectable by the audio matcher.
            NSString *key = [row objectForKey:@"id"];
            if (![ref.lastPathComponent isEqual:key]) {
                double ms = [[durations objectForKey:key] doubleValue];
                NSURL *chosen = [index lookup:@"0000000000000000000000" title:title artists:artists durationMS:ms];
                if (!ref && [chosen.lastPathComponent isEqual:key]) timed++;
                continue;
            }
            count++;
            NSString *line = [artists componentsJoinedByString:@", "];
            NSArray *variants = @[
                @[title, line],
                @[title, @"E", [@"Трек • " stringByAppendingString:line]],
                @[[NSString stringWithFormat:@"%@ • %@", title, line]],
                @[[NSString stringWithFormat:@"%@, Explicit, %@", title, line]],
                @[title, [@"E\u202f" stringByAppendingString:line]],
                @[[NSString stringWithFormat:@"%@\n\ufffc %@", title, line]],
                @[[NSString stringWithFormat:@"%@ — %@", title, line]],
                @[[NSString stringWithFormat:@"%@, Трек • %@", title, line]]
            ];
            for (NSArray *lines in variants) {
                tests++;
                NSURL *result = [index matchRow:nil lines:lines];
                if (!result) {
                    if (++misses <= 3) fprintf(stderr, "Miss: %s\n", lines.description.UTF8String);
                } else if (![ref isEqual:result]) {
                    if (++wrong <= 3) fprintf(stderr, "Wrong: %s\n", lines.description.UTF8String);
                }
            }
        }
        printf("%u/%lu tracks eligible, %u row cases, %u missed, %u mismatched\n",
               count, (unsigned long)rows.count, tests, misses, wrong);
        printf("%u additional matches with catalog duration supplied\n", timed);
        if (slava) printf("Slava KPSS with English credits: %u/%u unambiguous matches\n", bilingual, slava);
        return !count || wrong || misses;
    }
}
