#pragma once
#import <Foundation/Foundation.h>

// Immutable after construction. All lookups run outside the render callback.
@interface EACCatalog : NSObject {
    NSDictionary *_byID, *_byTitle, *_byArtist;
    NSUInteger _count;
}
- (instancetype)initWithRows:(NSArray *)rows matches:(NSArray *)matches;
- (NSUInteger)count;
- (NSUInteger)pairCount;
- (NSURL *)lookup:(NSString *)spotifyID title:(NSString *)title artists:(NSArray *)artists;
// List cells often expose only a title and subtitle. Playback still requires an ID.
- (NSURL *)matchRow:(NSString *)spotifyID lines:(NSArray *)lines;
@end
NSString *EACRowID(NSString *value);

// Read only track and artist links from the two community README formats.
// A row must also have a numeric ID in the corresponding storage manifest.
NSArray *EACCommunityRows(NSString *readme, NSDictionary *manifest, BOOL html);
