#pragma once
#import <Foundation/Foundation.h>

// Playback indexes are immutable. After publication only the UI thread
// reads or updates the separate list of Spotify display names.
@interface EACCatalog : NSObject {
    NSDictionary *_byID, *_byTitle, *_extraTitles, *_durations, *_byArtist, *_rejectedTitles, *_displayNames;
    NSDictionary *_spellingTitles, *_reviewedTitles, *_editionByID;
    NSSet *_rejectedIDs, *_rejectedSpellings, *_sourceIDs;
    NSMutableSet *_albumIDs;
    NSMutableDictionary *_albumNames;
    NSMutableDictionary *_rowTitles, *_learned, *_observedIDs;
    NSUInteger _count;
}
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches;
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches durations:(NSDictionary *)durations;
- (NSUInteger)count;
- (NSUInteger)pairCount;
// Additional audio verification is allowed only for a tested recording pair.
- (BOOL)useTransientSyncForID:(NSString *)spotifyID source:(NSURL *)source decodedSeconds:(double)seconds;
- (NSDictionary *)displayNameForID:(NSString *)spotifyID;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration;
// Read-only audio cache hint. A title alone never authorizes playback.
- (NSURL *)prefetchForInfo:(NSDictionary *)info;
// List cells often expose only a title and subtitle. Playback still requires an ID.
- (BOOL)rememberRow:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
// Session-only, revalidated playback evidence for compact rows with no artist.
- (BOOL)observeTrack:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists durationMS:(double)duration;
- (BOOL)recordPlayback:(NSString *)spotifyID source:(NSURL *)url;
- (void)restoreRowNames:(NSDictionary *)saved;
- (NSDictionary *)savedRowNames;
// Album evidence is independent of track resolution. Seed before publication,
// then read and extend on the main thread only for confirmed track matches.
- (void)importAlbums:(NSArray *)albums;
- (BOOL)rememberAlbum:(NSString *)albumID title:(NSString *)title artist:(NSString *)artist;
- (BOOL)hasAlbum:(NSString *)albumID title:(NSString *)title artist:(NSString *)artist;
- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines;
@end
NSDictionary *EACTrackInfo(NSString *sid, NSDictionary *fresh, NSString *oldID, NSDictionary *prior);
BOOL EACExplicitPrefix(NSString *value);
NSString *EACAlbumID(NSString *value);
NSString *EACAlbumSubtitle(NSString *value);
BOOL EACPlayCount(NSString *value);
NSArray *EACCommunityAlbums(NSString *readme, NSDictionary *manifest, BOOL html);
NSString *EACRowID(NSString *value);

// Accept titles and artists from either community README or its manifest.
// A row must also have a numeric ID in the corresponding storage manifest.
NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html, NSMutableDictionary *durations);
