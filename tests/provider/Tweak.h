#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

// Metadata-only stand-in. The test target never links Eevee or Pixie.
BOOL EeveePixieDownloadsAvailable(void);
dispatch_block_t EeveePixieReadDownloadedTrackURIs(void (^completion)(NSArray<NSString *> *));
void EeveePixieFetchLyricsMetadata(NSString *uri, void (^completion)(NSDictionary *));
