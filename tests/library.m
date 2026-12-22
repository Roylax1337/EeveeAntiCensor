#import "EACLibrary.h"
#import "Tweak.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

static BOOL loaded;
static int reads, cancellations, replies;
static NSString *const track = @"1111111111111111111111";


dispatch_block_t EeveePixieReadDownloadedTrackURIs(void (^completion)(NSArray<NSString *> *)) {
    if (!loaded) { completion(nil); return nil; }
    ++reads;
    completion(@[]);
    completion(nil); // A second reply must not clobber the first one.
    return ^{ ++cancellations; };
}

void EeveePixieFetchLyricsMetadata(NSString *uri, void (^completion)(NSDictionary *)) {
    assert([uri isEqual:@"spotify:track:1111111111111111111111"]);
    completion(@{@"name":@"Title", @"artist_name":@"Artist"});
}

int main(void) {
    @autoreleasepool {
        assert(EACLibrarySupported());
        EACLibraryRead(^(NSArray *absent) {
            assert(!absent && !reads);
            loaded = YES;
            EACLibraryRead(^(NSArray *rows) { abort(); });
            EACLibraryCancel();
            EACLibraryCancel();
            assert(cancellations == 1);
            EACLibraryRead(^(NSArray *rows) {
                assert(rows && !rows.count);
                ++replies;
                EACLibraryMetadata(track, ^(NSDictionary *info, BOOL unavailable) {
                    assert(!unavailable && [[info objectForKey:@"title"] isEqual:@"Title"]);
                    assert([[[info objectForKey:@"artists"] firstObject] isEqual:@"Artist"]);
                    assert(replies == 1 && cancellations == 1 && reads == 2);
                    puts("Late library load, duplicate replies, cancellation and metadata passed");
                    exit(0);
                });
            });
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ abort(); });
        dispatch_main();
    }
}
