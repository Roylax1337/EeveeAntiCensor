#pragma once
#import <Foundation/Foundation.h>

// Playback indexes are immutable. After publication only the UI thread
// reads or updates the separate list of Spotify display names.
@interface EACCatalog : NSObject {
    NSDictionary *_byID, *_byTitle, *_byArtist, *_rejectedTitles, *_displayNames;
    NSSet *_rejectedIDs;
    NSMutableDictionary *_rowTitles, *_learned;
    NSUInteger _count;
}
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches;
- (NSUInteger)count;
- (NSUInteger)pairCount;
- (NSDictionary *)displayNameForID:(NSString *)spotifyID;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
// List cells often expose only a title and subtitle. Playback still requires an ID.
- (BOOL)rememberRow:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
- (void)restoreRowNames:(NSDictionary *)saved;
- (NSDictionary *)savedRowNames;
- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines;
@end
NSString *EACRowID(NSString *value);

// Read only track and artist links from the two community README formats.
// A row must also have a numeric ID in the corresponding storage manifest.
NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html);
