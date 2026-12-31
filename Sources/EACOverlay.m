#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import "EACNative.h"
#import "EACCatalog.h"
#import "EACPlayer.h"
#import "EACQueue.h"

// No window, new gesture recognizers or interception of Spotify taps.
// All view access stays on main. The audio thread only publishes renderStamp.
static EACCatalog *indexForUI;
static NSCache<NSArray *, id> *rowMatches; // catalog URL for a hit, NSNumber for a miss or album
static NSHashTable<UIView *> *visibleRows;
static NSCache<NSString *, NSNumber *> *compactIDs;

static void refreshRows(void) {
    // When the catalog arrives, on-screen cells may never lay out again.
    // Also invalidate local misses after learning a Spotify display name.
    rowMatches = [NSCache new];
    rowMatches.countLimit = 1024;
    for (UIView *cell in visibleRows.allObjects)
        if (cell.window) EACRowLayout(cell);
}

void EACDisplayCatalog(EACCatalog *index) {
    indexForUI = index;
    compactIDs = [NSCache new];
    compactIDs.countLimit = 1024;
    refreshRows();
}

void EACDisplayResult(EACCatalog *index, NSString *sid, NSDictionary *info, NSURL *source) {
    if (index != indexForUI || sid.length != 22) return;
    // Use the worker's actual decision, including duration checks. Never
    // repeat fuzzy playback searches on the scrolling thread.
    if (!source) {
        if ([index recordPlayback:sid source:nil] && [compactIDs objectForKey:sid]) {
            [compactIDs removeObjectForKey:sid];
            refreshRows();
        }
        return;
    }
    NSString *album = info[@"album"], *credit = info[@"albumArtist"];
    if (!album.length) {
        NSDictionary *now = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
        if ([sid isEqual:EACRowID(now[MPNowPlayingInfoPropertyExternalContentIdentifier])]) {
            album = now[MPMediaItemPropertyAlbumTitle];
            credit = now[MPMediaItemPropertyAlbumArtist] ?: credit ?: now[MPMediaItemPropertyArtist];
        }
    }
    BOOL learned = [index rememberAlbum:info[@"albumID"] title:album artist:credit];
    if ([index rememberRow:sid title:info[@"title"] artists:info[@"artists"]]) {
        EACSaveRowNames(index.savedRowNames);
        refreshRows();
    } else if ([index recordPlayback:sid source:source] || learned) {
        refreshRows();
    }
}

@interface EACBadge : UILabel
@end
@implementation EACBadge
@end

static UIColor *accent(void) {
    return [UIColor colorWithRed:1 green:.38 blue:.46 alpha:1];
}

static EACBadge *badge(NSString *text) {
    EACBadge *v = [EACBadge new];
    v.userInteractionEnabled = NO;
    v.text = text;
    v.font = [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy];
    v.textAlignment = NSTextAlignmentCenter;
    v.backgroundColor = [UIColor colorWithWhite:.035 alpha:.94];
    v.textColor = accent();
    v.layer.cornerRadius = 3;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
    v.accessibilityLabel = @"Есть версия без цензуры";
    return v;
}

static EACBadge *catalogBadge(void) {
    EACBadge *marker = badge(@"E");
    marker.backgroundColor = accent();
    marker.textColor = UIColor.blackColor;
    return marker;
}

// Labels with inline artwork must continue to expose their original text
// to the matcher. Keep a snapshot only while our exact value is installed.
static char originalLineKey;
static UIImage *inlineBadge(void) {
    static UIImage *image;
    if (!image) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(14, 14)];
        image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [accent() setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 14, 14) cornerRadius:3] fill];
            NSDictionary *attributes = @{NSFontAttributeName:[UIFont systemFontOfSize:11 weight:UIFontWeightHeavy],
                                          NSForegroundColorAttributeName:UIColor.blackColor};
            CGSize size = [@"E" sizeWithAttributes:attributes];
            [@"E" drawAtPoint:CGPointMake((14-size.width)/2, (14-size.height)/2) withAttributes:attributes];
        }];
        image.accessibilityLabel = @"Есть версия без цензуры";
    }
    return image;
}

@interface EACGlyphStyle : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, strong) UIImage *image;
@property(nonatomic, strong) UIImage *appliedImage;
@property(nonatomic, copy) NSAttributedString *original;
@property(nonatomic, copy) NSAttributedString *applied;
@property(nonatomic, strong) NSTextAttachment *attachment;
@property(nonatomic) NSRange replaced;
@property(nonatomic, strong) UIColor *background;
@property(nonatomic) BOOL standalone;
@property(nonatomic) BOOL plain;
- (void)restore;
- (BOOL)style:(UIView *)view inline:(BOOL)inside;
@end

// Spotify uses both UILabel and read-only UITextView in Encore rows.
static NSAttributedString *lineOfView(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).attributedText;
    if ([view isKindOfClass:UITextView.class] && !((UITextView *)view).editable)
        return ((UITextView *)view).attributedText;
    return nil;
}

static void setLine(UIView *view, NSAttributedString *line) {
    if ([view isKindOfClass:UILabel.class]) ((UILabel *)view).attributedText = line;
    else if ([view isKindOfClass:UITextView.class] && !((UITextView *)view).editable)
        ((UITextView *)view).attributedText = line;
}

// Download, pin and explicit icons may share the same subtitle. Only
// replace a positively identified E, preserving the other attachments.
static NSRange inlineSlot(NSAttributedString *source) {
    NSString *text = source.string;
    // A compact row may expose title and credit in a single two-line label.
    NSRange newline = [text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet];
    NSUInteger start = newline.location != NSNotFound && NSMaxRange(newline) < text.length ? NSMaxRange(newline) : 0;
    if (start && [text characterAtIndex:start] == '\n' && start + 1 < text.length) ++start;
    NSUInteger insertion = start;
    for (NSUInteger i = start; i < MIN(text.length, start + 16); ++i) {
        unichar c = [text characterAtIndex:i];
        if ([NSCharacterSet.whitespaceCharacterSet characterIsMember:c] ||
            c == 0x200e || c == 0x200f || c == 0x200b) continue;
        if (c == 0xfffc) {
            NSTextAttachment *item = [source attribute:NSAttachmentAttributeName atIndex:i effectiveRange:NULL];
            if ([item isKindOfClass:NSTextAttachment.class]) {
                NSString *name = (item.image.accessibilityLabel ?: item.accessibilityLabel).lowercaseString;
                if ([name isEqual:@"e"] || [name containsString:@"explicit"]) return NSMakeRange(i, 1);
            }
            insertion = i + 1;
            continue;
        }
        if (c == 'E' && EACExplicitPrefix([text substringFromIndex:i])) return NSMakeRange(i, 2);
        break;
    }
    return NSMakeRange(insertion, 0);
}

@implementation EACGlyphStyle
- (BOOL)installed {
    UIView *view = self.view;
    if (!view || objc_getAssociatedObject(view, &originalLineKey) != self) return NO;
    if (self.appliedImage) return ((UIImageView *)view).image == self.appliedImage;
    NSAttributedString *current = lineOfView(view);
    if (!current.length || !self.applied) return NO;
    if (self.standalone) return [current isEqual:self.applied];
    // Some UILabel subclasses normalize font/color attributes on assignment.
    // Our own attachment is still unique to this installation.
    return self.attachment && self.replaced.location < current.length &&
        [current.string isEqual:self.applied.string] &&
        [current attribute:NSAttachmentAttributeName atIndex:self.replaced.location effectiveRange:NULL] == self.attachment;
}

- (void)restore {
    UIView *view = self.view;
    if (!view && !self.applied && !self.appliedImage) return;
    if (view && objc_getAssociatedObject(view, &originalLineKey) == self) {
        BOOL installed = [self installed];
        objc_setAssociatedObject(view, &originalLineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (installed && self.appliedImage) ((UIImageView *)view).image = self.image;
        else if (installed && self.plain) ((UILabel *)view).text = self.original.string;
        else if (installed && self.standalone) setLine(view, self.original);
        else if (self.attachment) {
            // Spotify may have edited the credit in place. Undo just our
            // attachment, never restore a previous song's text or colours.
            NSAttributedString *line = lineOfView(view);
            NSRange owned = NSMakeRange(installed ? self.replaced.location : NSNotFound, 1);
            for (NSUInteger i = 0; !installed && i < line.length;) {
                NSRange range;
                id value = [line attribute:NSAttachmentAttributeName atIndex:i effectiveRange:&range];
                if (value == self.attachment) { owned = range; break; }
                i = NSMaxRange(range);
            }
            if (owned.location != NSNotFound) {
                NSMutableAttributedString *restored = [line mutableCopy];
                if (installed) [restored replaceCharactersInRange:owned
                                            withAttributedString:[self.original attributedSubstringFromRange:self.replaced]];
                else [restored deleteCharactersInRange:owned];
                setLine(view, restored);
            }
        }
        if (self.standalone && self.applied && [view.backgroundColor isEqual:accent()]) view.backgroundColor = self.background;
    }
    self.view = nil;
    self.image = self.appliedImage = nil;
    self.original = self.applied = nil;
    self.attachment = nil;
    self.background = nil;
    self.standalone = NO;
    self.plain = NO;
}

- (BOOL)style:(UIView *)view inline:(BOOL)inside {
    if (view == self.view && view && inside == !self.standalone && [self installed]) {
        if (self.standalone && self.applied && ![view.backgroundColor isEqual:accent()]) view.backgroundColor = accent();
        return YES;
    }
    if (!view) return NO;
    if (inside && ![view isKindOfClass:UILabel.class] &&
        !([view isKindOfClass:UITextView.class] && !((UITextView *)view).editable)) return NO;
    [self restore];
    EACGlyphStyle *prior = objc_getAssociatedObject(view, &originalLineKey);
    if (prior && prior != self) [prior restore];
    if (!inside && [view isKindOfClass:UIImageView.class]) {
        UIImageView *icon = (UIImageView *)view;
        if (!icon.image || icon.animationImages.count) return NO;
        self.view = icon;
        self.image = icon.image;
        CGImageRef bitmap = icon.image.CGImage;
        CGImageAlphaInfo alpha = bitmap ? CGImageGetAlphaInfo(bitmap) : kCGImageAlphaOnly;
        BOOL opaque = alpha == kCGImageAlphaNone || alpha == kCGImageAlphaNoneSkipFirst || alpha == kCGImageAlphaNoneSkipLast;
        self.appliedImage = opaque ? inlineBadge() :
            [icon.image imageWithTintColor:accent() renderingMode:UIImageRenderingModeAlwaysOriginal];
        self.standalone = YES;
        objc_setAssociatedObject(view, &originalLineKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        icon.image = self.appliedImage;
        return YES;
    }
    NSAttributedString *source = lineOfView(view);
    BOOL plain = !source.length;
    if (!source.length && [view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if (label.text.length && label.font && label.textColor) {
            source = [[NSAttributedString alloc] initWithString:label.text
                attributes:@{NSFontAttributeName:label.font, NSForegroundColorAttributeName:label.textColor}];
        }
    }
    if (!source.length || source.length > 512 || (!inside && ![source.string isEqual:@"E"])) return NO;
    self.plain = plain;
    NSMutableAttributedString *line = [source mutableCopy];
    if (!inside) {
        self.background = view.backgroundColor;
        view.backgroundColor = accent();
        [line addAttribute:NSForegroundColorAttributeName value:UIColor.blackColor range:NSMakeRange(0, 1)];
    } else {
        // Keep Spotify's font, truncation, paragraph style and other icons.
        // Never eat a download/pin attachment just because it comes first.
        NSRange prefix = inlineSlot(source);
        NSTextAttachment *icon = [NSTextAttachment new];
        icon.image = inlineBadge();
        self.attachment = icon;
        self.replaced = prefix;
        UIFont *font = [view isKindOfClass:UILabel.class] ? ((UILabel *)view).font : ((UITextView *)view).font;
        icon.bounds = CGRectMake(0, round(font.capHeight/2-7), 14, 14);
        NSMutableAttributedString *part = [[NSAttributedString attributedStringWithAttachment:icon] mutableCopy];
        [part addAttribute:NSKernAttributeName value:@3 range:NSMakeRange(0, 1)];
        id paragraph = [source attribute:NSParagraphStyleAttributeName atIndex:MIN(prefix.location, source.length-1)
                          effectiveRange:NULL];
        if (paragraph) [part addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, 1)];
        [line replaceCharactersInRange:prefix withAttributedString:part];
    }
    self.view = view;
    self.standalone = !inside;
    self.original = source;
    self.applied = line;
    objc_setAssociatedObject(view, &originalLineKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    setLine(view, self.applied);
    // Keep UIKit's normalized value so a layout pass cannot repeatedly
    // reapply the same colours and trigger another layout.
    if (!inside && [lineOfView(view).string isEqual:@"E"]) self.applied = lineOfView(view);
    return YES;
}
@end

static BOOL shown(UIView *v) {
    return !v.hidden && v.alpha > .02 && ![v isKindOfClass:EACBadge.class];
}

static void place(UIView *v, UIView *host, CGRect frame) {
    if (!host) { [v removeFromSuperview]; return; }
    if (v.superview != host) [host addSubview:v];
    frame = CGRectIntegral(frame);
    if (!CGRectEqualToRect(v.frame, frame)) v.frame = frame;
}

static BOOL named(id object, const char *part) {
    return object && strstr(object_getClassName(object), part) != NULL;
}

// Only ask for known, zero-argument object getters. Do not retain player or
// list model objects in the catalog or inspect arbitrary ivars.
static id property(id object, NSString *name) {
    if (!object) return nil;
    @try {
        if ([object isKindOfClass:NSDictionary.class]) return object[name];
        SEL selector = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(object_getClass(object), selector);
        if (!method || method_getNumberOfArguments(method) != 2) return nil;
        char type[16];
        method_getReturnType(method, type, sizeof type);
        if (type[0] == '@' && type[1] != '?') return [object valueForKey:name];
    } @catch (__unused NSException *exception) {}
    return nil;
}

static NSString *stringValue(id value) {
    if ([value isKindOfClass:NSURL.class]) value = [value absoluteString];
    if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
    return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 512 ? value : nil;
}

static BOOL trackLabel(UIView *v) {
    if ([v isKindOfClass:UILabel.class] || named(v, "Label") || named(v, "TextView")) return YES;
    NSString *identifier = v.accessibilityIdentifier;
    return [identifier isEqual:@"TrackRowElement.Title"] || [identifier isEqual:@"TrackRowElement.Subtitle"] ||
           [identifier isEqual:@"TrackRowElement.Artist"];
}

static NSString *labelText(UIView *v) {
    if (!v) return nil;
    EACGlyphStyle *style = objc_getAssociatedObject(v, &originalLineKey);
    if (style && [style installed]) return stringValue(style.original);
    if ([v isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)v;
        return stringValue(label.text) ?: stringValue(label.attributedText) ?: stringValue(label.accessibilityLabel);
    }
    if (!trackLabel(v)) return nil;
    id text = property(v, @"text") ?: property(v, @"attributedText");
    if ([text isKindOfClass:NSArray.class] && [text count] <= 12) {
        NSMutableString *line = [NSMutableString string];
        for (id part in text) {
            NSString *chunk = stringValue(part) ?: stringValue(property(part, @"text"));
            if (chunk) [line appendString:chunk];
        }
        return stringValue(line) ?: stringValue(v.accessibilityLabel);
    }
    return stringValue(text) ?: stringValue(v.accessibilityLabel);
}

static NSString *trackKey(id uri) {
    return EACRowID(stringValue(uri) ?: stringValue(property(uri, @"absoluteString")));
}

static NSString *modelID(id model) {
    if (!model) return nil;
    id uri = stringValue(model) ?: property(model, @"URI") ?: property(model, @"uri");
    NSString *sid = trackKey(uri);
    if (sid) return sid;
    // A container URI (playlist/album) must not hide an explicit track URI.
    id trackURI = property(model, @"trackURI") ?: property(model, @"trackUri");
    if (trackURI) {
        sid = trackKey(trackURI);
        if (sid) return sid;
    }
    // Accept bare IDs only for track-specific getters, never generic item IDs.
    NSString *key = stringValue(property(model, @"trackIdentifier")) ?: stringValue(property(model, @"trackID"))
        ?: stringValue(property(model, @"trackId")) ?: stringValue(property(trackURI ?: uri, @"spt_trackIdentifier"));
    return key.length == 22 ? EACRowID([@"spotify:track:" stringByAppendingString:key]) : EACRowID(key);
}

static id itemForCell(UIView *cell) {
    if (![cell isKindOfClass:UITableViewCell.class] && ![cell isKindOfClass:UICollectionViewCell.class]) return nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UITableView.class] && [cell isKindOfClass:UITableViewCell.class]) {
            UITableView *table = (UITableView *)v;
            id source = table.dataSource;
            if (![source isKindOfClass:UITableViewDiffableDataSource.class]) return nil;
            NSIndexPath *path = [table indexPathForCell:(UITableViewCell *)cell];
            return path ? [(UITableViewDiffableDataSource *)source itemIdentifierForIndexPath:path] : nil;
        }
        if ([v isKindOfClass:UICollectionView.class] && [cell isKindOfClass:UICollectionViewCell.class]) {
            UICollectionView *list = (UICollectionView *)v;
            id source = list.dataSource;
            if (![source isKindOfClass:UICollectionViewDiffableDataSource.class]) return nil;
            NSIndexPath *path = [list indexPathForCell:(UICollectionViewCell *)cell];
            return path ? [(UICollectionViewDiffableDataSource *)source itemIdentifierForIndexPath:path] : nil;
        }
    }
    return nil;
}

static NSString *modelArtist(id model) {
    if (!model) return nil;
    id list = property(model, @"artists");
    if ([list isKindOfClass:NSArray.class]) {
        NSMutableArray *names = [NSMutableArray array];
        for (id part in list) {
            NSString *value = stringValue(part) ?: stringValue(property(part, @"name"));
            if (value) [names addObject:value];
            if (names.count == 12) break;
        }
        if (names.count) return [names componentsJoinedByString:@", "];
    }
    id artist = property(model, @"artist");
    return stringValue(property(model, @"artistName")) ?: stringValue(property(model, @"artistTitle"))
        ?: stringValue(artist) ?: stringValue(property(artist, @"name")) ?: stringValue(property(model, @"subtitle"));
}

// Spotify's artist header and album template are shared by multiple pages.
// Scope title lookup to the page owning the row, never to the whole window.
static char pageTitleKey;
static NSString *pageTitle(UIView *page) {
    NSHashTable *cache = objc_getAssociatedObject(page, &pageTitleKey);
    UIView *label = cache.anyObject;
    if ([label isDescendantOfView:page] && labelText(label)) return labelText(label);
    NSMutableArray<UIView *> *nodes = [NSMutableArray arrayWithObject:page];
    for (NSUInteger i = 0; i < nodes.count && i < 250; i++) {
        UIView *v = nodes[i];
        if ([v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class]) continue;
        if ([v.accessibilityIdentifier isEqual:@"Encore.AdaptiveTitle"] ||
            [v.accessibilityIdentifier isEqual:@"Components.Header.UI.Title"]) {
            NSMutableArray<UIView *> *titles = [NSMutableArray arrayWithObject:v];
            for (NSUInteger j = 0; j < titles.count && j < 20; ++j) {
                UIView *candidate = titles[j];
                if ([candidate isKindOfClass:UILabel.class] && labelText(candidate)) {
                    cache = [NSHashTable weakObjectsHashTable];
                    [cache addObject:candidate];
                    objc_setAssociatedObject(page, &pageTitleKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    return labelText(candidate);
                }
                [titles addObjectsFromArray:candidate.subviews];
            }
            if (stringValue(v.accessibilityLabel)) return stringValue(v.accessibilityLabel);
        }
        [nodes addObjectsFromArray:v.subviews];
    }
    for (UIResponder *r = page; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *controller = (UIViewController *)r;
        NSString *title = stringValue(controller.navigationItem.title) ?: stringValue(controller.title);
        if (title) return title;
        if ([r isKindOfClass:UINavigationController.class]) break;
    }
    return nil;
}

static UIView *owningPage(UIView *cell, NSString *identifier) {
    for (UIView *p = cell.superview; p; p = p.superview)
        if ([p.accessibilityIdentifier isEqual:identifier]) return p;
    return nil;
}

static NSString *albumIDForModel(id model) {
    return EACAlbumID(stringValue(model) ?: stringValue(property(model, @"uri")) ?: stringValue(property(model, @"URI")));
}

static NSString *itemTitle(id item) {
    return stringValue(property(item, @"trackTitle")) ?: stringValue(property(item, @"title"))
        ?: stringValue(property(item, @"name"));
}

static BOOL albumContainsMatch(id tracks, NSString *artist) {
    if (![tracks isKindOfClass:NSArray.class]) return NO;
    NSUInteger scanned = 0;
    for (id item in tracks) {
        if (++scanned > 100) break;
        id track = property(item, @"track") ?: item;
        NSString *title = itemTitle(track), *credit = modelArtist(track) ?: artist;
        NSArray *lines = title && credit.length ? @[title, credit] : @[];
        if ([indexForUI matchRow:modelID(track) lines:lines]) return YES;
    }
    return NO;
}

// An album name only becomes eligible after matching a real member track.
// A playlist title or a recommended record below the album is not evidence.
static void rememberRelease(id track, UIView *cell, NSString *artist, BOOL albumRow) {
    id album = property(track, @"album");
    NSString *albumID = albumIDForModel(album) ?: EACAlbumID(stringValue(property(track, @"albumURI")));
    NSString *title = itemTitle(album) ?: stringValue(property(track, @"albumTitle"))
        ?: stringValue(property(track, @"albumName"));
    NSString *credit = modelArtist(album) ?: artist;
    if (!title && albumRow) {
        UIView *page = owningPage(cell, @"CreativeWorkPlatform.CreativeWorkTemplateView");
        if (page && !owningPage(cell, @"creator-page")) {
            for (UIResponder *r = page; r; r = r.nextResponder) {
                if (![r isKindOfClass:UIViewController.class]) continue;
                NSString *pageID = EACAlbumID(stringValue(property(r, @"spt_pageURI")));
                if (pageID && (!albumID || [pageID isEqual:albumID])) {
                    albumID = pageID;
                    title = pageTitle(page);
                    break;
                }
            }
        }
    }
    if ((title || albumID) && [indexForUI rememberAlbum:albumID title:title artist:credit]) refreshRows();
}

static BOOL skipRow(UIView *view) {
    NSUInteger depth = 0;
    for (UIResponder *r = view; r; r = r.nextResponder)
        if (++depth > 100 || named(r, "EeveeSettings") || named(r, "EACStatusView") ||
            named(r, "NowPlayingBarViewController") || named(r, "InformationElementsUnit") ||
            named(r, "HeaderElementsUnit") || named(r, "NowPlaying_ContentLayerPlatformImpl") ||
            named(r, "CoverArtTiltView")) return YES;
    return NO;
}

// Cache by cell contents, not by the cell's address. Reused rows can switch
// from a matching item to an unrelated one without changing the index path.
@interface EACRowState : EACGlyphStyle
@property(nonatomic, weak) NSCache *cache;
@property(nonatomic, copy) NSArray *signature;
@property(nonatomic, strong) NSURL *source;
@property(nonatomic, strong) EACBadge *marker;
@property(nonatomic, weak) UIView *titleNode;
@property(nonatomic, weak) UIView *detailNode;
@property(nonatomic, weak) UIView *glyphNode;
@property(nonatomic, copy) NSString *displayTitle;
@property(nonatomic, copy) NSString *displayDetail;
@property(nonatomic) CGRect referenceFrame;
@property(nonatomic, weak) UIView *referenceNode;
@property(nonatomic) BOOL matched;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL rechecked;
- (void)clear;
- (void)discard;
@end
@implementation EACRowState
- (void)clear {
    [self restore];
    [self.marker removeFromSuperview];
    self.referenceNode = nil;
}
- (void)discard {
    [self clear];
    self.cache = rowMatches;
    self.signature = nil;
    self.source = nil;
    self.matched = NO;
    self.titleNode = self.detailNode = self.glyphNode = nil;
    self.displayTitle = self.displayDetail = nil;
}
@end

static char rowKey;
static EACRowState *stateForRow(UIView *cell) {
    EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
    if (!state) {
        state = [EACRowState new];
        objc_setAssociatedObject(cell, &rowKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static BOOL isTrackView(UIView *v) {
    return named(v, "TrackRowView") || named(v, "TrackCell") || named(v, "QueueCell");
}

// Encore can wrap the actual UILabel, with pin/download attachments in
// the parent only. Match the same text, not an arbitrary label in the row.
static BOOL backingLabel(UIView *child, UIView *wrapper, NSString *line) {
    if (!wrapper || wrapper == child ||
        !([child isKindOfClass:UILabel.class] ||
          ([child isKindOfClass:UITextView.class] && !((UITextView *)child).editable)) ||
        ![child isDescendantOfView:wrapper]) return NO;
    NSString *outer = labelText(wrapper);
    if ([line isEqual:outer]) return YES;
    NSCharacterSet *icons = [NSCharacterSet characterSetWithCharactersInString:@" \u00a0\u202f\u200b\u200e\u200f\ufffc"];
    NSString *inner = [line stringByTrimmingCharactersInSet:icons];
    return inner.length && [inner isEqual:[outer stringByTrimmingCharactersInSet:icons]];
}

static BOOL explicitGlyph(UIView *v) {
    CGSize size = v.bounds.size;
    // A replacement UIImage can lose Spotify's accessibility label. Treat
    // the same icon as explicit only while our exact image is still there.
    EACGlyphStyle *style = objc_getAssociatedObject(v, &originalLineKey);
    if (style.standalone && [style installed]) return YES;
    if (size.width < 7 || size.width > 24 || size.height < 8 || size.height > 24) return NO;
    NSString *imageName = [v isKindOfClass:UIImageView.class] ? ((UIImageView *)v).image.accessibilityLabel.lowercaseString : nil;
    return [imageName isEqual:@"e"] || [imageName isEqual:@"explicit"] ||
        (named(v, "Explicit") || [v.accessibilityIdentifier.lowercaseString containsString:@"explicit"] ||
         [v.accessibilityLabel.lowercaseString isEqual:@"explicit"] || [v.accessibilityLabel isEqual:@"E"] ||
         [labelText(v) isEqual:@"E"]);
}

static UIView *glyphContent(UIView *view) {
    if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UILabel.class]) return view;
    for (UIView *child in view.subviews) {
        if (shown(child) && ([child isKindOfClass:UIImageView.class] || [labelText(child) isEqual:@"E"])) return child;
    }
    return view;
}

// Center on the stock glyph even if its origin is flush with the row edge.
// A larger replacement must stay inside the row after integral rounding.
static CGRect glyphFrame(CGRect target, CGRect bounds) {
    if (CGRectIsEmpty(target) || !CGRectIntersectsRect(bounds, target)) return CGRectZero;
    CGFloat side = ceil(MAX(13, MIN(18, MIN(target.size.width, target.size.height))));
    if (bounds.size.width < side || bounds.size.height < side) return CGRectZero;
    CGFloat x = round(CGRectGetMidX(target)-side/2);
    CGFloat y = round(CGRectGetMidY(target)-side/2);
    return CGRectMake(MAX(CGRectGetMinX(bounds), MIN(x, CGRectGetMaxX(bounds)-side)),
                      MAX(CGRectGetMinY(bounds), MIN(y, CGRectGetMaxY(bounds)-side)), side, side);
}

static BOOL rowSize(CGSize size) {
    return size.width >= 84 && size.height >= 30 && size.height <= 420;
}

// Swipe actions translate the contentView within a stationary cell. Measure
// in the moving coordinate space even when a row is partly off the screen.
static UIView *rowCanvas(UIView *cell) {
    UIView *content = nil;
    if ([cell isKindOfClass:UITableViewCell.class]) content = ((UITableViewCell *)cell).contentView;
    else if ([cell isKindOfClass:UICollectionViewCell.class]) content = ((UICollectionViewCell *)cell).contentView;
    return content.superview && rowSize(content.bounds.size) ? content : cell;
}

static void attachMarker(EACRowState *state, UIView *cell, UIView *anchor, CGRect frame) {
    UIView *host = anchor;
    UIView *content = rowCanvas(cell);
    while (host && host != content && host != cell) {
        CGRect local = [content convertRect:frame toView:host];
        if (CGRectContainsRect(host.bounds, local)) break;
        host = host.superview;
    }
    if (!host || host == cell) host = content;
    CGRect local = [content convertRect:frame toView:host];
    if (!state.marker) state.marker = catalogBadge();
    state.referenceNode = anchor;
    state.referenceFrame = [anchor convertRect:anchor.bounds toView:host];
    place(state.marker, host, local);
    if (host.subviews.lastObject != state.marker) [host bringSubviewToFront:state.marker];
}

// An opaque Encore label cannot accept an attachment. Use only a free
// leading slot on its own line, never the end of the title or a download icon.
static CGRect leadingSlot(UIView *label, CGRect line, UIView *canvas, NSArray<UIView *> *views) {
    if (!label || CGRectIsEmpty(line)) return CGRectZero;
    CGFloat end = floor(CGRectGetMinX(line));
    CGFloat y = round(CGRectGetMidY(line));
    CGFloat start = MAX(ceil(CGRectGetMinX(canvas.bounds)), end - 17);
    if (end - start < 12) return CGRectZero;
    for (NSUInteger i = 0; i < views.count && i < 96; ++i) {
        UIView *v = views[i];
        if (v == label || v == canvas || !shown(v) || CGRectIsEmpty(v.bounds) ||
            [label isDescendantOfView:v] || [v isDescendantOfView:label]) continue;
        CGRect f = [v convertRect:v.bounds toView:canvas];
        if (CGRectGetMaxY(f) <= y-7 || CGRectGetMinY(f) >= y+7 ||
            CGRectGetMinX(f) >= end || CGRectGetMaxX(f) <= start) continue;
        start = ceil(CGRectGetMaxX(f));
        if (end - start < 12) return CGRectZero;
    }
    CGFloat side = MIN(14, end-start);
    return CGRectMake(start, floor(y-side/2), side, side);
}

static void updateRow(UIView *cell) {
    if (!rowSize(cell.bounds.size) || !shown(cell)) return;
    EACRowState *state = stateForRow(cell);
    NSMutableArray *views = [NSMutableArray arrayWithObject:cell];
    NSMutableArray<UIView *> *labels = [NSMutableArray array];
    NSString *sid = nil, *albumID = nil;
    UIView *glyph = nil;
    CGRect art = CGRectZero, explicit = CGRectZero;
    UIView *canvas = rowCanvas(cell);
    CGFloat width = canvas.bounds.size.width;
    BOOL card = canvas.bounds.size.height > 138 || canvas.bounds.size.height > .8 * width;
    BOOL trackRow = isTrackView(cell);
    UIView *content = nil;
    NSString *spoken = nil;
    for (NSUInteger i = 0; i < views.count && i < 96; ++i) {
        UIView *v = views[i];
        if (!shown(v)) continue;
        // A shelf can contain many independent tracks. Never combine their
        // text or copy the first child's ID onto the enclosing card.
        if (v != cell && ([v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class] ||
            [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class])) continue;
        NSString *identifier = stringValue(v.accessibilityIdentifier);
        if (!sid && [identifier containsString:@"track"]) sid = EACRowID(identifier);
        if (!albumID) albumID = EACAlbumID(identifier);
        if (v != cell && isTrackView(v) && rowSize(v.bounds.size)) {
            // A shelf containing multiple independent rows is not itself a track.
            if (content && ![v isDescendantOfView:content]) { [state discard]; return; }
            trackRow = YES;
            content = v;
        }
        BOOL media = [identifier isEqual:@"TrackRowElement.Media"] || [identifier isEqual:@"Artwork.Row.Library"];
        if ([identifier hasPrefix:@"TrackRowElement."]) trackRow = YES;
        CGSize size = v.bounds.size;
        if (explicitGlyph(v)) {
            glyph = glyphContent(v);
            explicit = [v convertRect:v.bounds toView:canvas];
            continue;
        }
        if (v != cell && size.width >= 24 && fabs(size.width-size.height) < 4 &&
            (media || [v isKindOfClass:UIImageView.class] || named(v, "Image") || named(v, "Artwork"))) {
            CGRect frame = [v convertRect:v.bounds toView:canvas];
            BOOL aligned = card ? size.width >= width * .54 : CGRectGetMidX(frame) < width * .38;
            if ((media || aligned) && frame.size.width > art.size.width &&
                CGRectIntersectsRect(canvas.bounds, frame)) art = frame;
        }
        if (trackLabel(v)) [labels addObject:v];
        // Some Encore labels wrap other labels or a separate ExplicitBadge.
        if (![v isKindOfClass:UILabel.class]) [views addObjectsFromArray:v.subviews];
    }
    [labels sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect x = [a convertRect:a.bounds toView:canvas], y = [b convertRect:b.bounds toView:canvas];
        CGFloat d = CGRectGetMidY(x) - CGRectGetMidY(y);
        if (!d) d = x.origin.x - y.origin.x;
        return d < 0 ? NSOrderedAscending : d > 0 ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *lines = [NSMutableArray array];
    CGRect first = CGRectZero, second = CGRectZero, rank = CGRectZero;
    UIView *titleLabel = nil, *subtitle = nil;
    for (UIView *v in labels) {
        NSString *line = labelText(v);
        if (!line) continue;
        CGRect frame = [v convertRect:v.bounds toView:canvas];
        if ([line isEqual:@"E"] && frame.size.width <= 20) { glyph = v; explicit = frame; continue; }
        if (CGRectGetMinX(frame) > width*.85 || !CGRectIntersectsRect(canvas.bounds, frame)) continue;
        if (!CGRectIsEmpty(art) && CGRectGetMinY(frame) < CGRectGetMaxY(art)-3 &&
            frame.origin.x < CGRectGetMaxX(art)-3) continue;
        // Album and chart ranks occupy the leading gutter.
        if (!card && frame.origin.x < width*.13 && frame.size.width < 36 && line.length <= 4 &&
            [line rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound) {
            rank = frame;
            continue;
        }
        // Ignore small icon-only labels, including the playing equalizer.
        if (frame.size.width <= 24 &&
            [line rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location == NSNotFound) continue;
        if (backingLabel(v, titleLabel, line)) {
            titleLabel = v;
            first = frame;
            continue;
        }
        if (!lines.count) {
            first = frame;
            titleLabel = v;
        }
        // The playing indicator indents the title while the artist stays put.
        else if (!subtitle && CGRectGetMidY(frame) > CGRectGetMidY(first)+6 &&
                 CGRectGetMinX(frame) >= CGRectGetMinX(first)-36 &&
                 CGRectGetMinX(frame) < CGRectGetMinX(first)+72) {
            second = frame;
            subtitle = v;
            if (!glyph && EACExplicitPrefix(line))
                explicit = CGRectMake(CGRectGetMinX(frame), CGRectGetMidY(frame)-7, 14, 14);
        }
        if (backingLabel(v, subtitle, line)) {
            subtitle = v;
            second = frame;
            continue;
        }
        if (v == subtitle || ![lines containsObject:line]) [lines addObject:line];
    }
    NSString *detail = labelText(subtitle);
    NSString *albumArtist = EACAlbumSubtitle(detail);
    BOOL ranked = !CGRectIsEmpty(rank);
    BOOL popular = NO;
    UIView *creator = nil;
    if (!albumArtist && !albumID && (ranked || trackRow || (!card && !CGRectIsEmpty(art)))) {
        NSString *count = EACExplicitPrefix(detail) ? [detail substringFromIndex:2] : detail;
        count = [count stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \ufffc"]];
        if (count.length && [NSCharacterSet.decimalDigitCharacterSet characterIsMember:[count characterAtIndex:0]] &&
            EACPlayCount(count)) {
            creator = owningPage(cell, @"creator-page");
            popular = creator != nil;
        }
    }
    if (trackRow || sid || titleLabel || !CGRectIsEmpty(explicit)) {
        spoken = stringValue(content.accessibilityLabel) ?: stringValue(cell.accessibilityLabel);
        if (!sid) sid = EACRowID(spoken);
    }
    id model = property(cell, @"viewModel") ?: property(content, @"viewModel");
    id track = property(cell, @"track") ?: property(content, @"track") ?: property(model, @"track");
    id item = (!sid || lines.count < 2 || popular || albumArtist) ? itemForCell(cell) : nil;
    NSString *modelKey = modelID(track) ?: modelID(model) ?: modelID(cell) ?: modelID(content);
    if (sid && modelKey && ![modelKey isEqual:sid]) { model = nil; track = nil; }
    sid = sid ?: modelKey;
    id itemTrack = property(item, @"track") ?: item;
    NSString *itemKey = modelID(itemTrack) ?: modelID(item);
    if (sid && itemKey && ![itemKey isEqual:sid]) item = nil;
    else {
        sid = sid ?: itemKey;
        track = track ?: itemTrack;
    }

    id album = nil;
    id tracks = nil;
    if (!popular && (albumArtist || (!sid && !trackRow))) {
        albumID = albumID ?: albumIDForModel(model) ?: albumIDForModel(item) ?: albumIDForModel(cell);
        if (albumArtist || albumID || named(cell, "AlbumRow") || named(model, "AlbumRow")) {
            album = property(model, @"album") ?: property(item, @"album") ?: property(cell, @"album") ?: model ?: item;
            albumID = albumID ?: albumIDForModel(album) ?: EACAlbumID(spoken);
        }
    }
    BOOL release = albumArtist != nil || (!sid && !popular && (albumID || album));
    if (release) {
        if (!albumArtist.length) {
            NSString *splitArtist = lines.count > 2 ? lines.lastObject : nil;
            albumArtist = modelArtist(album) ?: modelArtist(model) ?: splitArtist ?: detail;
        }
        tracks = property(album, @"tracks") ?: property(model, @"tracks") ?: property(cell, @"tracks");
        if (![tracks isKindOfClass:NSArray.class]) tracks = nil;
    } else if (popular || lines.count < 2) {
        NSString *title = popular ? lines.firstObject : itemTitle(track) ?: itemTitle(model);
        NSString *artist = modelArtist(track) ?: modelArtist(model) ?: modelArtist(item);
        // In Popular the second line is a play count. Keep the actual label
        // for positioning, but never use that count as an artist credit.
        if (popular) {
            if (!artist || [artist isEqual:detail] || EACPlayCount(artist)) artist = pageTitle(creator);
            [lines removeAllObjects];
        }
        if (title && artist) [lines setArray:@[title, artist]];
        else if (lines.count && artist) [lines addObject:artist];
        else if (title && !lines.count) [lines addObject:title];
    }
    if (!release && !sid && !trackRow && detail.length &&
        [detail rangeOfString:@"^(Playlist|Плейлист|Artist|Исполнитель|Podcast|Подкаст) *[·•∙⋅‧]"
                      options:NSRegularExpressionSearch|NSCaseInsensitiveSearch].location != NSNotFound) {
        [state discard];
        return;
    }
    if (!release && ((!sid && !lines.count && !spoken) || (card && !trackRow && !sid && CGRectIsEmpty(art)))) {
        [state discard];
        return;
    }
    state.titleNode = titleLabel;
    state.detailNode = subtitle;
    state.glyphNode = glyph;
    state.displayTitle = labelText(titleLabel);
    state.displayDetail = detail;
    NSString *releaseTitle = release ? (lines.firstObject ?: itemTitle(album)) : nil;
    NSArray *signature = release ? @[@"album", albumID ?: @"", releaseTitle ?: @"", albumArtist ?: @"", @([tracks count])] :
                                   @[@"track", sid ?: @"", [lines copy], spoken ?: @""];
    if (state.cache != rowMatches || ![state.signature isEqual:signature]) {
        state.signature = signature;
        state.cache = rowMatches;
        id known = [rowMatches objectForKey:signature];
        if (!known) {
            NSURL *source = release ? nil : [indexForUI matchRow:sid lines:lines];
            if (!release && !source && spoken && ![lines containsObject:spoken] &&
                (!lines.count || [spoken localizedCaseInsensitiveContainsString:lines.firstObject])) {
                source = [indexForUI matchRow:sid lines:@[spoken]];
            }
            known = (id)source ?: @(release && [indexForUI hasAlbum:albumID title:releaseTitle artist:albumArtist]);
            [rowMatches setObject:known forKey:signature];
            if (source && sid) {
                [compactIDs setObject:@YES forKey:sid];
                EACRememberSource(indexForUI, sid, source);
            }
        }
        state.source = [known isKindOfClass:NSURL.class] ? known : nil;
        state.matched = state.source != nil || [known boolValue];
        if (release && !state.matched && albumContainsMatch(tracks, albumArtist)) {
            state.matched = YES;
            if ([indexForUI rememberAlbum:albumID title:releaseTitle artist:albumArtist]) refreshRows();
        }
        if (!release && state.matched) {
            NSString *artist = popular ? (lines.count > 1 ? lines[1] : nil) :
                modelArtist(track) ?: (lines.count > 1 ? lines[1] : nil);
            rememberRelease(track ?: model, cell, artist, !card && !popular && (ranked || trackRow) && CGRectIsEmpty(art));
        }
    }
    if (!release && !state.matched && sid && lines.count < 2 && [compactIDs objectForKey:sid].boolValue)
        state.matched = YES;
    if (!state.matched) { [state clear]; return; }

    // Prefer the actual Spotify E. Otherwise prefix the artist, keeping
    // download and pin icons in front. Single-line layouts prefix the title.
    if (glyph ? [state style:glyph inline:NO] :
        ((second.size.width >= 32 || !CGRectIsEmpty(explicit)) && [state style:subtitle inline:YES])) {
        [state.marker removeFromSuperview];
        state.referenceNode = nil;
        return;
    }
    UIView *anchor = glyph ?: subtitle;
    CGRect frame = CGRectZero;
    if (!CGRectIsEmpty(explicit)) {
        frame = glyphFrame(explicit, canvas.bounds);
    } else {
        frame = leadingSlot(subtitle, second, canvas, views);
        if (CGRectIsEmpty(frame)) {
            if (first.size.width >= 32 && [state style:titleLabel inline:YES]) {
                [state.marker removeFromSuperview];
                state.referenceNode = nil;
                return;
            }
            anchor = titleLabel;
            frame = leadingSlot(titleLabel, first, canvas, views);
        }
    }
    if (CGRectIsEmpty(frame) || !CGRectContainsRect(canvas.bounds, frame)) {
        [state clear];
        return;
    }
    [state restore];
    attachMarker(state, cell, anchor, frame);
}

static void decorate(UIView *cell) {
    [UIView performWithoutAnimation:^{ updateRow(cell); }];
}

void EACRowWillReuse(id row) {
    [visibleRows removeObject:row];
    EACRowState *state = objc_getAssociatedObject(row, &rowKey);
    if (!state) return;
    objc_setAssociatedObject(row, &rowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{ [state clear]; }];
}

static BOOL activeRowWindow(UIView *view) {
    UIWindow *window = view.window;
    return window.isKeyWindow && window.windowLevel == UIWindowLevelNormal &&
           [window.windowScene.session.role isEqual:UIWindowSceneSessionRoleApplication] &&
           UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

// Inspect only the nodes captured by the last layout. Walking every
// cell's hierarchy or re-running catalog lookups per scroll frame is costly.
static BOOL nodeChanged(UIView *cell, UIView *node, NSString *text) {
    if (!node) return text != nil;
    if (![node isDescendantOfView:cell] || !shown(node)) return YES;
    NSString *actual = labelText(node);
    return actual != text && ![actual isEqual:text];
}

static BOOL needsRepair(UIView *cell, EACRowState *state) {
    if (!state || state.cache != rowMatches) return YES;
    if (nodeChanged(cell, state.titleNode, state.displayTitle) ||
        nodeChanged(cell, state.detailNode, state.displayDetail)) return YES;
    if (!state.matched) return NO;
    UIView *view = state.view;
    if (view) return !shown(view) || ![view isDescendantOfView:cell] || ![state installed] ||
        (state.standalone && state.applied && ![view.backgroundColor isEqual:accent()]);
    UIView *anchor = state.referenceNode;
    return !anchor || !shown(anchor) || ![anchor isDescendantOfView:cell] ||
           ![state.marker isDescendantOfView:cell] || state.marker.superview.subviews.lastObject != state.marker ||
           !CGRectEqualToRect(state.referenceFrame, [anchor convertRect:anchor.bounds toView:state.marker.superview]);
}

void EACRowLayout(id row) {
    UIView *cell = row;
    if (!cell.window) {
        EACRowWillReuse(cell);
        return;
    }
    if (!rowSize(cell.bounds.size)) return;
    if (!visibleRows) visibleRows = [NSHashTable weakObjectsHashTable];
    [visibleRows addObject:cell];
    if (!indexForUI) return;
    EACRowState *state = stateForRow(cell);
    if (state.pending) return;
    state.pending = YES;
    __weak UIView *weak = cell;
    // Run after Spotify finishes laying out nested Encore views. The main
    // queue runs during tracking too. A reuse invalidates the queued work.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *live = weak;
        state.pending = NO;
        if (!live || objc_getAssociatedObject(live, &rowKey) != state) return;
        if (!activeRowWindow(live) || !rowSize(live.bounds.size)) return;
        if (skipRow(live)) { EACRowWillReuse(live); return; }
        decorate(live);
        // Encore can replace an already styled image as well as install a
        // late subtitle. Check both cases once per reuse, including tracking.
        if (!state.rechecked) {
            state.rechecked = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 65 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                UIView *candidate = weak;
                if (candidate.window && objc_getAssociatedObject(candidate, &rowKey) == state &&
                    (!state.matched || !state.glyphNode || needsRepair(candidate, state)))
                    EACRowLayout(candidate);
            });
        }
    });
}

static BOOL insideRow(UIView *view) {
    for (UIView *parent = view.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:UITableViewCell.class] || [parent isKindOfClass:UICollectionViewCell.class])
            return YES;
    }
    return NO;
}

static void styleList(UIScrollView *list, BOOL changesOnly) {
    NSArray *cells = [list isKindOfClass:UITableView.class] ?
        (NSArray *)((UITableView *)list).visibleCells : (NSArray *)((UICollectionView *)list).visibleCells;
    for (UIView *cell in cells) {
        if (!rowSize(cell.bounds.size) || !shown(cell)) continue;
        EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
        if (changesOnly && (state.pending || !needsRepair(cell, state))) continue;
        decorate(cell);
    }
}

void EACListLayout(id object) {
    static char queuedKey;
    UIScrollView *list = object;
    if (!indexForUI || !list.window || !shown(list) || list.bounds.size.width < 84 ||
        objc_getAssociatedObject(list, &queuedKey)) return;
    // Let UIKit finish its own layout transaction before asking for visible
    // cells. Keep the guard installed during the pass to prevent recursion.
    objc_setAssociatedObject(list, &queuedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIScrollView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIScrollView *live = weakList;
        if (!live) return;
        if (activeRowWindow(live) && shown(live) && !skipRow(live) &&
            CGRectIntersectsRect(live.window.bounds, [live convertRect:live.bounds toView:live.window]))
            styleList(live, YES);
        objc_setAssociatedObject(live, &queuedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}

// A badge can resolve a recording even when the player only sent a URI.
// Restrict positional hints to the open queue at its top. A playlist, search
// result or scrolled queue must never be treated as the next three songs.
static BOOL queueTitle(UIView *view) {
    if (view.bounds.size.height < 18 || view.bounds.size.height > 64) return NO;
    BOOL native = [view isKindOfClass:UILabel.class];
    if (!native && !named(view, "Label")) return NO;
    NSString *title = native ? ((UILabel *)view).text : labelText(view);
    return [title isEqual:@"Queue"] || [title isEqual:@"Очередь"] ||
           [title isEqual:@"Очередь воспроизведения"] || [title isEqual:@"Очередь треков"];
}

static void warmQueue(UIWindow *window, NSString *key, UIView *heading, NSArray<UIView *> *extra) {
    if (!heading || !key || !indexForUI) return;
    CGRect header = [heading convertRect:heading.bounds toView:window];
    if (!CGRectIntersectsRect(header, window.bounds)) return;
    UIView *sheet = heading.superview;
    while (sheet && (sheet.bounds.size.height < 180 || sheet.bounds.size.width < window.bounds.size.width * .65))
        sheet = sheet.superview;
    if (!sheet) return;
    // Reject a similarly titled song, playlist or search result.
    for (UIView *v = heading; v && v != sheet; v = v.superview)
        if ([v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class]) return;
    NSMutableArray *candidates = [NSMutableArray array];
    NSArray *all = [visibleRows.allObjects ?: @[] arrayByAddingObjectsFromArray:extra];
    for (UIView *cell in all) {
        if (cell.window != window || !shown(cell) || ![cell isDescendantOfView:sheet] ||
            cell.bounds.size.width < window.bounds.size.width * .6 || cell.bounds.size.height > 138) continue;
        EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
        NSArray *signature = state.signature;
        if (state.cache != rowMatches || signature.count != 4 || ![signature.firstObject isEqual:@"track"]) continue;
        CGRect rect = [cell convertRect:cell.bounds toView:window];
        if (CGRectGetMidY(rect) <= CGRectGetMaxY(header) || !CGRectIntersectsRect(window.bounds, rect)) continue;
        UIView *hit = [window hitTest:CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect)) withEvent:nil];
        if (![hit isDescendantOfView:cell]) continue;
        for (UIView *v = cell.superview; v && v != sheet.superview; v = v.superview) {
            if (![v isKindOfClass:UIScrollView.class]) continue;
            UIScrollView *scroll = (UIScrollView *)v;
            if (scroll.dragging || scroll.decelerating || scroll.contentOffset.y + scroll.adjustedContentInset.top > 6)
                return;
        }
        NSMutableDictionary *row = [NSMutableDictionary dictionary];
        if ([signature[1] length]) row[@"id"] = signature[1];
        NSString *title = [signature[2] firstObject];
        if (title) row[@"title"] = title;
        if (state.source) row[@"source"] = state.source;
        [candidates addObject:@{@"y":@(CGRectGetMidY(rect)), @"row":row}];
    }
    [candidates sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"y" ascending:YES]]];
    NSMutableArray *rows = [NSMutableArray array];
    CGFloat last = -100;
    for (NSDictionary *candidate in candidates) {
        CGFloat y = [candidate[@"y"] doubleValue];
        if (y - last < 12) continue;
        last = y;
        [rows addObject:candidate[@"row"]];
        if (rows.count >= EACQueueDepth + 1) break;
    }
    if (rows.count) EACVisibleQueue(indexForUI, key, [rows copy]);
}

// Render each level once on main. Keep all four bars visible while measuring.
static UIImage *signalBars(int level) {
    static UIImage *icons[5];
    level = MIN(4, MAX(0, level));
    if (icons[level]) return icons[level];
    UIColor *active = level == 1 ? UIColor.systemRedColor :
                      level == 2 ? UIColor.systemYellowColor : UIColor.systemGreenColor;
    UIColor *inactive = [UIColor colorWithWhite:1 alpha:.27];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(15, 12)];
    UIImage *icon = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        for (int i = 0; i < 4; ++i) {
            CGFloat height = 3 + 3 * i;
            CGRect frame = CGRectMake(i * 4, 12 - height, 3, height);
            [(i < level ? active : inactive) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:.8] fill];
        }
    }];
    icons[level] = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    return icons[level];
}

// The visible pill is 32 pt high. Its transparent margins keep a 44 pt
// touch target without occupying another row in Spotify's controls.
@interface EACModeButton : UIButton
@property(nonatomic, strong) UIView *pill;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic, strong) UIImageView *chevron;
@property(nonatomic, strong) UILabel *caption;
@property(nonatomic, strong) EACBadge *fallback;
@end

@implementation EACModeButton
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.showsMenuAsPrimaryAction = YES;
    self.accessibilityHint = @"Выбрать режим подмены или изменить исключение для трека";
    self.pill = [UIView new];
    self.pill.userInteractionEnabled = NO;
    self.pill.backgroundColor = [UIColor colorWithWhite:.075 alpha:.94];
    self.pill.layer.cornerRadius = 16;
    self.pill.layer.shadowOpacity = .18;
    self.pill.layer.shadowOffset = CGSizeMake(0, 1);
    self.pill.layer.shadowRadius = 4;
    self.caption = [UILabel new];
    self.caption.textColor = UIColor.whiteColor;
    self.caption.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.caption.adjustsFontSizeToFitWidth = YES;
    self.caption.minimumScaleFactor = .85;
    self.symbol = [UIImageView new];
    self.symbol.contentMode = UIViewContentModeScaleAspectFit;
    self.chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold]]];
    self.chevron.contentMode = UIViewContentModeScaleAspectFit;
    self.chevron.tintColor = [UIColor colorWithWhite:1 alpha:.75];
    [self addSubview:self.pill];
    self.fallback = catalogBadge();
    self.fallback.hidden = YES;
    [self.pill addSubview:self.fallback];
    [self.pill addSubview:self.symbol];
    [self.pill addSubview:self.caption];
    [self.pill addSubview:self.chevron];
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.pill.alpha = highlighted ? .72 : 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    self.pill.frame = CGRectMake(0, 6, width, 32);
    CGFloat extra = self.fallback.hidden ? 0 : 22;
    self.fallback.frame = CGRectMake(12, 8, 16, 16);
    self.symbol.frame = CGRectMake(12+extra, 8, 16, 16);
    self.caption.frame = CGRectMake(35+extra, 0, MAX(0, width-64-extra), 32);
    self.chevron.frame = CGRectMake(width-21, 11, 10, 10);
}
@end

@interface EACOverlay : NSObject
@property(nonatomic, strong) EACBadge *mini;
@property(nonatomic, strong) EACBadge *playerMarker;
@property(nonatomic, strong) EACGlyphStyle *playerStyle;
@property(nonatomic, strong) EACModeButton *button;
@property(nonatomic, weak) UIView *artwork;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic) BOOL reading;
@property(nonatomic, copy) NSString *menuID;
@property(nonatomic) BOOL menuExcluded;
@property(nonatomic, strong) EACTransferInfo *transfer;
@property(nonatomic, copy) NSString *menuReason;
@property(nonatomic) NSUInteger menuRetryID;
@end

@implementation EACOverlay
- (void)selectMode:(BOOL)enabled {
    EACSetReplacementEnabled(enabled);
    [self tick];
}

- (UIMenu *)modeMenu:(BOOL)enabled track:(NSString *)key excluded:(BOOL)excluded {
    __weak EACOverlay *weak = self;
    UIAction *replace = [UIAction actionWithTitle:@"Автоподмена"
        image:[UIImage systemImageNamed:@"waveform"] identifier:nil handler:^(__unused UIAction *action) {
        [weak selectMode:YES];
    }];
    UIAction *spotify = [UIAction actionWithTitle:@"Всегда Spotify"
        image:[UIImage systemImageNamed:@"music.note"] identifier:nil handler:^(__unused UIAction *action) {
        [weak selectMode:NO];
    }];
    replace.state = enabled ? UIMenuElementStateOn : UIMenuElementStateOff;
    spotify.state = enabled ? UIMenuElementStateOff : UIMenuElementStateOn;
    UIMenu *modes = [UIMenu menuWithTitle:@"Для всех треков" image:nil identifier:nil
        options:UIMenuOptionsDisplayInline children:@[replace, spotify]];
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    NSUInteger token = self.menuRetryID;
    BOOL catalogRetry = self.transfer.catalogRetry;
    if (self.menuReason && ((key && token) || catalogRetry)) {
        [items addObject:[UIAction actionWithTitle:@"Повторить попытку"
            image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(__unused UIAction *action) {
            if (catalogRetry) {
                EACRefreshCatalog(^(__unused EACCatalogResult result) { [weak tick]; });
            } else {
                EACRetryAudio(key, token);
                [weak tick];
            }
        }]];
    }
    if (key) {
        [items addObject:[UIAction actionWithTitle:excluded ? @"Убрать из исключений" : @"Исключить этот трек"
            image:[UIImage systemImageNamed:excluded ? @"plus.circle" : @"minus.circle"]
            identifier:nil handler:^(__unused UIAction *action) {
            EACSetTrackExcluded(key, !excluded);
            [weak tick];
        }]];
    }
    [items addObject:modes];
    return [UIMenu menuWithTitle:self.menuReason ?: @"AntiCensor" children:items];
}

- (void)paint:(EACStatus)status track:(NSString *)key excluded:(BOOL)excluded {
    BOOL enabled = EACReplacementEnabled();
    NSString *text = @"Автоподмена", *symbol = @"waveform";
    UIImage *bars = nil;
    UIColor *color = [UIColor colorWithWhite:.82 alpha:1];
    if (excluded) {
        text = @"В исключениях";
        symbol = @"minus.circle";
    } else if (!enabled) {
        text = @"Spotify";
        symbol = @"music.note";
    } else if (status.phase == EACPaused) {
        text = @"Пауза";
        symbol = @"pause.fill";
    } else if (status.phase == EACReplacing) {
        text = @"Подмена";
        color = [UIColor colorWithRed:30/255. green:215/255. blue:96/255. alpha:1];
    } else if (status.catalogCount < 0 || status.phase == EACDownloadFailed || status.phase == EACDecodeFailed) {
        text = status.catalogCount < 0 ? @"Нет базы" :
               status.phase == EACDownloadFailed ? @"Сбой загрузки" : @"Сбой аудио";
        symbol = @"exclamationmark.triangle.fill";
        color = UIColor.systemOrangeColor;
    } else if (status.phase == EACDownloading && self.transfer.caption) {
        text = self.transfer.caption;
        if (self.transfer.reason) {
            symbol = @"clock.arrow.circlepath";
            color = UIColor.systemOrangeColor;
        } else {
            bars = signalBars(self.transfer.signal);
        }
    } else if (status.phase == EACSyncing || status.phase == EACDownloading || status.catalogCount == 0) {
        BOOL sync = status.phase == EACSyncing;
        text = sync ? @"Синхронизация" : @"Загрузка";
        symbol = sync ? @"waveform" : @"arrow.down.circle";
        color = [UIColor colorWithRed:.37 green:.87 blue:.86 alpha:1];
    } else if (status.phase == EACWaitingAudio) {
        text = @"Ожидание";
        symbol = @"clock";
    } else if (status.phase == EACMissing) {
        text = @"Нет в базе";
        symbol = @"music.note";
    } else if (status.phase == EACUnsupported) {
        text = @"Нужна скорость 1×";
        symbol = @"speedometer";
    }
    if (!self.mini) {
        self.mini = badge(@"E");
        self.mini.layer.cornerRadius = 5;
        self.mini.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    }
    // Mini-player E is the catalog indicator. Reserve green for audio
    // actually being replaced, including after a pause or route change.
    self.mini.textColor = status.phase == EACReplacing ? color : accent();
    self.mini.accessibilityLabel = [@"AntiCensor · " stringByAppendingString:text];
    if (!self.button) self.button = [[EACModeButton alloc] initWithFrame:CGRectZero];
    NSString *reason = (enabled && !excluded) ? self.transfer.reason : nil;
    NSUInteger token = reason ? self.transfer.retryID : 0;
    if (!self.button.menu || self.button.selected != enabled || self.menuExcluded != excluded ||
        self.menuRetryID != token || (self.menuReason != reason && ![self.menuReason isEqual:reason]) ||
        (self.menuID != key && ![self.menuID isEqual:key])) {
        self.menuReason = reason;
        self.menuRetryID = token;
        self.menuID = key;
        self.menuExcluded = excluded;
        self.button.selected = enabled;
        self.button.menu = [self modeMenu:enabled track:key excluded:excluded];
    }
    BOOL changed = ![self.button.caption.text isEqual:text];
    if (changed) self.button.caption.text = text;
    if (bars) {
        if (self.button.symbol.image != bars) self.button.symbol.image = bars;
    } else if (changed) {
        UIImageSymbolConfiguration *configuration =
            [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
        self.button.symbol.image = [UIImage systemImageNamed:symbol withConfiguration:configuration];
    }
    self.button.symbol.tintColor = color;
    self.button.accessibilityLabel = reason ?
        [self.mini.accessibilityLabel stringByAppendingFormat:@" · %@", reason] : self.mini.accessibilityLabel;
}

// Liquid Glass animates the card inside the bar and can scale the artwork
// independently. Find the leading square by its unscaled size, as Eevee does.
static UIView *miniCover(UIView *bar, UIView *current) {
    if (!bar) return nil;
    UIView *cover = nil;
    CGFloat left = CGRectGetMinX(bar.bounds) + CGRectGetWidth(bar.bounds) / 3;
    NSMutableArray<UIView *> *nodes = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < nodes.count && i < 96; ++i) {
        UIView *v = nodes[i];
        if (!shown(v) || [v isKindOfClass:UILabel.class]) continue;
        if ([v isKindOfClass:UIVisualEffectView.class]) {
            [nodes addObjectsFromArray:((UIVisualEffectView *)v).contentView.subviews];
            continue;
        }
        [nodes addObjectsFromArray:v.subviews];
        if ([v isKindOfClass:UIButton.class] || [v isKindOfClass:UIScrollView.class]) continue;
        CGSize size = v.bounds.size;
        if (size.width < 24 || size.width > 80 || fabs(size.height - size.width) > 2) continue;
        CGRect f = [v convertRect:v.bounds toView:bar];
        if (!CGRectIntersectsRect(f, bar.bounds) || CGRectGetMidX(f) < CGRectGetMinX(bar.bounds)) continue;
        // Keep the same view through a spring or a quick reversal, even
        // when the dock briefly moves it out of the leading third.
        if (v == current && CGRectGetMidX(f) < CGRectGetMidX(bar.bounds)) return v;
        if (CGRectGetMinX(f) < left) {
            left = CGRectGetMinX(f);
            cover = v;
        }
    }
    return cover;
}

- (void)showMini:(UIView *)bar {
    EACBadge *mini = self.mini;
    UIView *cover = miniCover(bar, mini.superview);
    if (!cover) { [mini removeFromSuperview]; return; }
    // Keep the badge inside the rounded mask, including circular covers.
    // Its position now follows the artwork's animation between status reads.
    CGRect b = cover.bounds;
    CGFloat radius = cover.clipsToBounds ? MIN(cover.layer.cornerRadius, CGRectGetWidth(b) / 2) : 0;
    CGFloat inset = ceil(MAX(0, radius - mini.layer.cornerRadius) * .3);
    CGRect frame = CGRectMake(CGRectGetMaxX(b) - 16 - inset, CGRectGetMaxY(b) - 16 - inset, 16, 16);
    [UIView performWithoutAnimation:^{
        place(mini, cover, frame);
        if (cover.subviews.lastObject != mini) [cover bringSubviewToFront:mini];
    }];
}

// The full player has a dedicated metadata controller, not a track row.
// Reuse a native glyph when present. Layouts without one put E in the control.
- (void)showAvailability:(BOOL)available inInfo:(UIView *)info {
    UIView *glyph = nil;
    CGRect slot = CGRectZero;
    if (available && info) {
        NSMutableArray<UIView *> *nodes = [NSMutableArray arrayWithObject:info];
        for (NSUInteger i = 0; i < nodes.count && i < 100; ++i) {
            UIView *v = nodes[i];
            if (!shown(v)) continue;
            if (explicitGlyph(v)) {
                CGRect frame = glyphFrame([v convertRect:v.bounds toView:info], info.bounds);
                if (!CGRectIsEmpty(frame) &&
                    CGRectIntersectsRect(info.window.bounds, [info convertRect:frame toView:info.window])) {
                    glyph = glyphContent(v);
                    slot = frame;
                    break;
                }
            }
            [nodes addObjectsFromArray:v.subviews];
        }
    }
    if (glyph && !self.playerStyle) self.playerStyle = [EACGlyphStyle new];
    if (CGRectIsEmpty(slot) || [self.playerStyle style:glyph inline:NO]) {
        if (!glyph) [self.playerStyle restore];
        [self.playerMarker removeFromSuperview];
    } else {
        if (!self.playerMarker) self.playerMarker = catalogBadge();
        place(self.playerMarker, info, slot);
        if (info.subviews.lastObject != self.playerMarker) [info bringSubviewToFront:self.playerMarker];
    }
    BOOL hidden = !available || !CGRectIsEmpty(slot);
    if (self.button.fallback.hidden != hidden) {
        self.button.fallback.hidden = hidden;
        [self.button setNeedsLayout];
    }
    if (!hidden) self.button.accessibilityLabel =
        [self.mini.accessibilityLabel stringByAppendingString:@", есть версия без цензуры"];
}

// This view is shared with album and playlist headers. Only consider
// artwork inside the full player, outside the mini-player.
static BOOL playerCover(UIView *v) {
    if (!named(v, "CoverArtTiltView")) return NO;
    for (UIView *p = v.superview; p; p = p.superview) {
        if (named(p, "NowPlaying_BarImpl") || named(p.nextResponder, "NowPlaying_BarImpl")) return NO;
        if (named(p, "NowPlaying_") || named(p.nextResponder, "NowPlaying_")) return YES;
    }
    return NO;
}

static CGFloat distanceToCenter(UIView *art, UIWindow *window) {
    if (art.window != window || art.bounds.size.width <= 160 || !playerCover(art)) return INFINITY;
    for (UIView *v = art; v && v != window; v = v.superview)
        if (!shown(v)) return INFINITY;
    CGRect f = [art convertRect:art.bounds toView:window];
    if (!CGRectIntersectsRect(window.bounds, f)) return INFINITY;
    return fabs(CGRectGetMidX(f) - CGRectGetMidX(window.bounds));
}

// The status tick owns placement as in beta 6. Do not hook the artwork
// or modify Spotify's constraints during interactive transitions.
- (void)showPlayer:(UIView *)header artwork:(UIView *)art {
    // Use the nearest interactive parent so the badge can be tapped even
    // when the artwork itself is a non-interactive UIImageView.
    UIView *host = art ?: header;
    while (host && !host.userInteractionEnabled) host = host.superview;
    if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
    UIView *anchor = art ?: header;
    CGRect b = [anchor convertRect:anchor.bounds toView:host];
    CGFloat preferred = ceil(self.button.caption.intrinsicContentSize.width) +
                        (self.button.fallback.hidden ? 65 : 87);
    BOOL showingProgress = [self.button.caption.text isEqual:self.transfer.caption];
    CGFloat width = MAX(showingProgress ? 190 : 96, preferred);
    width = MIN(width, CGRectGetWidth(host.bounds)-32);
    if (art) width = MIN(width, CGRectGetWidth(b)-24);
    CGRect f = CGRectMake(CGRectGetMaxX(b)-width-12, CGRectGetMaxY(b)-50, width, 44);
    if (!art) {
        // Canvas / video mode: below the header, clear of the more button.
        while (host && host.bounds.size.height < 160) host = host.superview;
        if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
        b = [header convertRect:header.bounds toView:host];
        width = MIN(MAX(96, preferred), CGRectGetWidth(host.bounds)-32);
        f = CGRectMake(CGRectGetMinX(host.bounds)+16, CGRectGetMaxY(b)+4, width, 44);
    }
    if (width < 96 || !CGRectContainsRect(host.bounds, f)) {
        [self.button removeFromSuperview];
        return;
    }
    place(self.button, host, f);
    if (host.subviews.lastObject != self.button) [host bringSubviewToFront:self.button];
}

- (void)render:(EACStatus)status window:(UIWindow *)window track:(NSString *)key excluded:(BOOL)excluded available:(BOOL)available {
    [self paint:status track:key excluded:excluded];
    UIView *bar = nil, *header = nil, *info = nil;
    UIView *current = self.artwork;
    CGFloat distance = distanceToCenter(current, window);
    UIView *art = isfinite(distance) ? current : nil;
    NSMutableArray<UIScrollView *> *lists = [NSMutableArray array];
    NSMutableArray<UIView *> *standalone = [NSMutableArray array];
    UIView *queueHeading = nil;
    NSMutableArray<UIView *> *nodes = [NSMutableArray arrayWithObject:window];
    // Spotify reuses UIKit views for multiple pages. Only consider visible
    // views in the foreground window, without forcing any controller to load.
    for (NSUInteger i = 0; i < nodes.count && i < 1800; ++i) {
        UIView *v = nodes[i];
        if (!shown(v) || v == self.button) continue;
        if ([v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class]) continue;
        if (!queueHeading && key && queueTitle(v)) queueHeading = v;
        // Some result previews use a standalone Encore row, outside UIKit
        // lists. Anchor to its own bounds so it travels with the contents.
        if (indexForUI && ![v isKindOfClass:UITableViewCell.class] &&
            ![v isKindOfClass:UICollectionViewCell.class] &&
            (isTrackView(v) || [v.accessibilityIdentifier isEqual:@"TrackRowElement.Media"] ||
             [v.accessibilityIdentifier isEqual:@"Artwork.Row.Library"]) && !insideRow(v) && !skipRow(v)) {
            // Search previews and Up Next can use a standalone track view.
            // Stop the outer traversal here to avoid a second badge on its artwork container.
            if (isTrackView(v) && rowSize(v.bounds.size)) {
                decorate(v);
                [standalone addObject:v];
                continue;
            }
            for (UIView *row = v.superview; row; row = row.superview) {
                if (row.bounds.size.height > 138 || [row isKindOfClass:UIScrollView.class]) break;
                if (row.bounds.size.width >= 160 && row.bounds.size.height >= 30) {
                    decorate(row);
                    [standalone addObject:row];
                    break;
                }
            }
        }
        if ([v isKindOfClass:UILabel.class]) continue;
        UIResponder *controller = v.nextResponder;
        if ([controller isKindOfClass:UIViewController.class]) {
            if (named(controller, "EeveeSettings")) continue;
            if (named(controller, "InformationElementsUnit") &&
                CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) {
                info = v;
                continue;
            }
            if (named(controller, "NowPlayingBarViewController")) bar = v;
            else if (!bar && named(controller, "NowPlayingBarContainerViewController")) bar = v;
            else if (named(controller, "NowPlaying_") && named(controller, "HeaderElementsUnit")) header = v;
        }
        if (playerCover(v)) {
            CGFloat d = distanceToCenter(v, window);
            if (EACPreferCover(d, distance, art && art == current)) {
                distance = d;
                art = v;
            }
            continue;
        }
        if ([v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class]) {
            if (v.bounds.size.width >= 84 && v.bounds.size.height >= 30 &&
                CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window]))
                [lists addObject:(UIScrollView *)v];
        }
        [nodes addObjectsFromArray:v.subviews];
    }
    [self showMini:available ? bar : nil];
    [self showAvailability:available inInfo:info];
    self.artwork = art;
    [self showPlayer:header artwork:art];
    if (indexForUI) {
        for (UIScrollView *list in lists) {
            if (list == bar || (bar && [list isDescendantOfView:bar]) || skipRow(list)) continue;
            styleList(list, NO);
        }
        if (queueHeading) warmQueue(window, key, queueHeading, standalone);
    }
}

- (void)tick {
    UIApplication *app = UIApplication.sharedApplication;
    if (self.reading || app.applicationState != UIApplicationStateActive) return;
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive ||
            ![scene.session.role isEqual:UIWindowSceneSessionRoleApplication]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.isKeyWindow || window.windowLevel != UIWindowLevelNormal) continue;
            self.reading = YES;
            __weak UIWindow *screen = window;
            EACReadPlayerStatus(^(EACStatus status, NSString *key, bool excluded, bool available, EACTransferInfo *info) {
                self.reading = NO;
                self.transfer = info;
                UIWindow *live = screen;
                if (live.isKeyWindow && app.applicationState == UIApplicationStateActive && status.phase != EACConflict)
                    [self render:status window:live track:key excluded:excluded available:available];
            });
            return;
        }
    }
}

- (void)start {
    if (self.timer) return;
    self.timer = [NSTimer timerWithTimeInterval:.55 repeats:YES block:^(__unused NSTimer *timer) {
        [self tick];
    }];
    self.timer.tolerance = .07;
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    [self tick];
}

- (void)stop {
    [self.timer invalidate];
    self.timer = nil;
}
@end

void EACStartUI(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            EACOverlay *ui = [EACOverlay new];
            NSNotificationCenter *events = NSNotificationCenter.defaultCenter;
            [events addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { [ui start]; }];
            [events addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) { [ui stop]; }];
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [ui start];
        });
    });
}
