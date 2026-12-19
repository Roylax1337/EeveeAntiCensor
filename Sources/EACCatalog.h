#pragma once
#import <Foundation/Foundation.h>

// Playback indexes are immutable. After publication only the UI thread
// reads or updates the separate list of Spotify display names.
@interface EACCatalog : NSObject {
    NSDictionary *_byID, *_byTitle, *_extraTitles, *_durations, *_byArtist, *_rejectedTitles, *_displayNames;
    NSDictionary *_spellingTitles;
    NSSet *_rejectedIDs, *_rejectedSpellings;
    NSMutableDictionary *_rowTitles, *_learned, *_observedIDs;
    NSUInteger _count;
}
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches;
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches durations:(NSDictionary *)durations;
- (NSUInteger)count;
- (NSUInteger)pairCount;
- (NSDictionary *)displayNameForID:(NSString *)spotifyID;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration;
// List cells often expose only a title and subtitle. Playback still requires an ID.
- (BOOL)rememberRow:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
// Session-only, revalidated playback evidence for compact rows with no artist.
- (BOOL)observeTrack:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration;
- (void)restoreRowNames:(NSDictionary *)saved;
- (NSDictionary *)savedRowNames;
- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines;
@end
BOOL EACExplicitPrefix(NSString *value);
NSString *EACRowID(NSString *value);

// Accept titles and artists from either community README or its manifest.
// A row must also have a numeric ID in the corresponding storage manifest.
NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html, NSMutableDictionary *durations);
