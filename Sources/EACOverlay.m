#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "EACNative.h"
#import "EACCatalog.h"

// No window, new gesture recognizers or interception of Spotify taps.
// All view access stays on main. The audio thread only publishes renderStamp.
static EACCatalog *indexForUI;
static NSCache<NSArray *, NSNumber *> *rowMatches;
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

void EACDisplayMatch(EACCatalog *index, NSString *sid, NSDictionary *info) {
    if (index != indexForUI || sid.length != 22) return;
    if ([index rememberRow:sid title:info[@"title"] artists:info[@"artists"]]) {
        EACSaveRowNames(index.savedRowNames);
        refreshRows();
    } else if ([index observeTrack:sid title:info[@"title"] artists:info[@"artists"] durationMS:[info[@"durationMS"] doubleValue]]) {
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

static NSString *modelID(id model) {
    if (!model) return nil;
    id uri = stringValue(model) ?: property(model, @"URI") ?: property(model, @"uri")
        ?: property(model, @"trackURI") ?: property(model, @"trackUri");
    NSString *sid = EACRowID(stringValue(uri) ?: stringValue(property(uri, @"absoluteString")));
    if (sid) return sid;
    // Accept bare IDs only for track-specific getters, never generic item IDs.
    NSString *key = stringValue(property(model, @"trackIdentifier")) ?: stringValue(property(model, @"trackID"))
        ?: stringValue(property(model, @"trackId")) ?: stringValue(property(uri, @"spt_trackIdentifier"));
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

// A URI in an accessibility identifier does not mean that the catalog has
// an ID mapping. Still read the model when an album omits the artist line.
static NSString *rowID(UIView *cell, UIView *content, NSString *sid, NSMutableArray *lines) {
    if (sid && lines.count >= 2) return sid;
    id model = property(cell, @"viewModel") ?: property(content, @"viewModel");
    id track = property(cell, @"track") ?: property(content, @"track") ?: property(model, @"track");
    NSString *modelKey = modelID(track) ?: modelID(model) ?: modelID(cell) ?: modelID(content);
    if (sid && modelKey && ![modelKey isEqual:sid]) return sid;
    sid = sid ?: modelKey;
    id item = nil;
    if (!sid || lines.count < 2) {
        item = itemForCell(cell);
        id itemTrack = property(item, @"track") ?: item;
        NSString *itemKey = modelID(itemTrack) ?: modelID(item);
        if (!sid || !itemKey || [itemKey isEqual:sid]) {
            sid = sid ?: itemKey;
            if (!track) track = itemTrack;
        } else item = nil;
    }
    if (lines.count < 2) {
        NSString *title = stringValue(property(track, @"trackTitle")) ?: stringValue(property(track, @"title"))
            ?: stringValue(property(track, @"name")) ?: stringValue(property(model, @"title"));
        NSString *artist = modelArtist(track) ?: modelArtist(model) ?: modelArtist(item);
        if (title && artist) [lines setArray:@[title, artist]];
        else if (lines.count && artist) [lines addObject:artist];
        else if (title && !lines.count) [lines addObject:title];
    }
    return sid;
}

static BOOL skipRow(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder)
        if (named(r, "EeveeSettings") || named(r, "EACStatusView") ||
            named(r, "NowPlayingBarViewController") || named(r, "InformationElementsUnit")) return YES;
    return NO;
}

// Cache by cell contents, not by the cell's address. Reused rows can switch
// from a matching item to an unrelated one without changing the index path.
@interface EACRowState : NSObject
@property(nonatomic, weak) NSCache *cache;
@property(nonatomic, copy) NSArray *signature;
@property(nonatomic, strong) EACBadge *marker;
@property(nonatomic) BOOL matched;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL rechecked;
@property(nonatomic, weak) UIView *insetLabel;
@property(nonatomic) CGRect originalFrame;
@property(nonatomic) CGRect insetFrame;
- (void)reserveSpaceIn:(UIView *)label;
- (void)clear;
@end
@implementation EACRowState
- (void)reserveSpaceIn:(UIView *)label {
    UIView *previous = self.insetLabel;
    // Restore only our own change. Spotify may already have re-laid out
    // the row, for example during rotation or a cell reconfiguration.
    if (previous && CGRectEqualToRect(previous.frame, self.insetFrame)) {
        if (previous == label) return;
        previous.frame = self.originalFrame;
    }
    self.insetLabel = label;
    if (!label) return;
    self.originalFrame = label.frame;
    CGRect smaller = label.frame;
    smaller.origin.x += 17;
    smaller.size.width -= 17;
    self.insetFrame = smaller;
    label.frame = smaller;
}
- (void)clear {
    [self reserveSpaceIn:nil];
    [self.marker removeFromSuperview];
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

static BOOL explicitGlyph(UIView *v) {
    CGSize size = v.bounds.size;
    return size.width >= 7 && size.width <= 24 && size.height >= 8 && size.height <= 24 &&
        (named(v, "Explicit") || [v.accessibilityIdentifier.lowercaseString containsString:@"explicit"] ||
         [v.accessibilityLabel.lowercaseString isEqual:@"explicit"] || [v.accessibilityLabel isEqual:@"E"] ||
         [labelText(v) isEqual:@"E"]);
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

static void decorate(UIView *cell) {
    EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
    if (!rowSize(cell.bounds.size) || !shown(cell)) {
        [state clear];
        return;
    }
    NSMutableArray *views = [NSMutableArray arrayWithObject:cell];
    NSMutableArray<UIView *> *labels = [NSMutableArray array];
    NSString *sid = nil;
    CGRect art = CGRectZero, explicit = CGRectZero;
    CGFloat width = cell.bounds.size.width;
    BOOL card = cell.bounds.size.height > 138 || cell.bounds.size.height > .8 * width;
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
        if (v != cell && isTrackView(v) && rowSize(v.bounds.size)) {
            // A shelf containing multiple independent rows is not itself a track.
            if (content && ![v isDescendantOfView:content]) { [state clear]; return; }
            trackRow = YES;
            content = v;
        }
        BOOL media = [identifier isEqual:@"TrackRowElement.Media"] || [identifier isEqual:@"Artwork.Row.Library"];
        if ([identifier hasPrefix:@"TrackRowElement."]) trackRow = YES;
        CGSize size = v.bounds.size;
        if (explicitGlyph(v)) {
            explicit = [v convertRect:v.bounds toView:cell];
            continue;
        }
        if (v != cell && size.width >= 24 && fabs(size.width-size.height) < 4 &&
            (media || [v isKindOfClass:UIImageView.class] || named(v, "Image") || named(v, "Artwork"))) {
            CGRect frame = [v convertRect:v.bounds toView:cell];
            BOOL aligned = card ? size.width >= width * .54 : CGRectGetMidX(frame) < width * .38;
            if ((media || aligned) && frame.size.width > art.size.width &&
                CGRectIntersectsRect(cell.bounds, frame)) art = frame;
        }
        if (trackLabel(v)) [labels addObject:v];
        // Some Encore labels wrap other labels or a separate ExplicitBadge.
        if (![v isKindOfClass:UILabel.class]) [views addObjectsFromArray:v.subviews];
    }
    [labels sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect x = [a convertRect:a.bounds toView:cell], y = [b convertRect:b.bounds toView:cell];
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
        CGRect frame = v == state.insetLabel && CGRectEqualToRect(v.frame, state.insetFrame) ?
            [v.superview convertRect:state.originalFrame toView:cell] : [v convertRect:v.bounds toView:cell];
        if ([line isEqual:@"E"] && frame.size.width <= 20) { explicit = frame; continue; }
        if (CGRectGetMinX(frame) > width*.85 || !CGRectIntersectsRect(cell.bounds, frame)) continue;
        if (!CGRectIsEmpty(art) && CGRectGetMinY(frame) < CGRectGetMaxY(art)-3 &&
            frame.origin.x < CGRectGetMaxX(art)-3) continue;
        // Album and chart ranks occupy the leading gutter.
        if (!card && frame.origin.x < width*.13 && frame.size.width < 36 && line.length <= 4 &&
            [line rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound) {
            rank = frame;
            continue;
        }
        if (!lines.count) {
            first = frame;
            titleLabel = v;
        }
        else if (!subtitle && CGRectGetMidY(frame) > CGRectGetMidY(first)+6 &&
                 CGRectGetMinX(frame) >= CGRectGetMinX(first)-4 &&
                 CGRectGetMinX(frame) < CGRectGetMinX(first)+72) {
            second = frame;
            subtitle = v;
            if (EACExplicitPrefix(line))
                explicit = CGRectMake(CGRectGetMinX(frame), CGRectGetMidY(frame)-7, 14, 14);
        }
        if (v == subtitle || ![lines containsObject:line]) [lines addObject:line];
    }
    sid = rowID(cell, content, sid, lines);
    // Keep the visual labels even when the accessible label is present.
    // They often have different punctuation or the latter omits the artist.
    if (trackRow || sid || titleLabel || !CGRectIsEmpty(explicit)) {
        spoken = stringValue(content.accessibilityLabel) ?: stringValue(cell.accessibilityLabel);
        if (!sid) sid = EACRowID(spoken);
    }
    if ((!sid && !lines.count && !spoken) || (card && !trackRow && !sid && CGRectIsEmpty(art))) {
        [state clear];
        return;
    }
    if (!state) state = stateForRow(cell);
    NSArray *signature = @[sid ?: @"", [lines copy], spoken ?: @""];
    if (state.cache != rowMatches || ![state.signature isEqual:signature]) {
        state.signature = signature;
        state.cache = rowMatches;
        NSNumber *known = [rowMatches objectForKey:signature];
        if (!known) {
            BOOL matched = [indexForUI matchRow:sid lines:lines] != nil;
            if (!matched && spoken && ![lines containsObject:spoken] &&
                (!lines.count || [spoken localizedCaseInsensitiveContainsString:lines.firstObject])) {
                matched = [indexForUI matchRow:sid lines:@[spoken]] != nil;
            }
            known = @(matched);
            [rowMatches setObject:known forKey:signature];
            if (sid && matched) [compactIDs setObject:known forKey:sid];
        }
        state.matched = known.boolValue;
    }
    // A compact row may expose only the URI. Do not let a cached negative
    // survive a richer view of this track in search or the queue.
    if (!state.matched && sid && lines.count < 2 && [compactIDs objectForKey:sid].boolValue)
        state.matched = YES;
    if (!state.matched) { [state clear]; return; }
    CGRect frame = CGRectZero;
    UIView *inset = nil;
    // Replace the native glyph in situ. For a plain subtitle reserve the
    // same leading slot. Never put a second E on the artwork.
    if (!CGRectIsEmpty(explicit)) {
        frame = glyphFrame(explicit, cell.bounds);
    } else if (subtitle && second.size.width >= 36 && CGAffineTransformIsIdentity(subtitle.transform)) {
        inset = subtitle;
        frame = CGRectMake(CGRectGetMinX(second), CGRectGetMidY(second)-7, 14, 14);
    } else if (!CGRectIsEmpty(first) && CGRectGetMinX(first) >= MAX(CGRectGetMaxX(rank), CGRectGetMaxX(art))+17) {
        frame = CGRectMake(CGRectGetMinX(first)-17, CGRectGetMidY(first)-7, 14, 14);
    } else if (!CGRectIsEmpty(first) && CGRectGetMaxX(first)+56 <= width) {
        frame = CGRectMake(CGRectGetMaxX(first)+4, CGRectGetMidY(first)-7, 14, 14);
    } else if (first.size.width >= 48 && CGAffineTransformIsIdentity(titleLabel.transform)) {
        inset = titleLabel;
        frame = CGRectMake(CGRectGetMinX(first), CGRectGetMidY(first)-7, 14, 14);
    }
    if (CGRectIsEmpty(frame) || !CGRectContainsRect(cell.bounds, frame)) {
        [state clear];
        return;
    }
    [state reserveSpaceIn:inset];
    if (!state.marker) state.marker = catalogBadge();
    place(state.marker, cell, frame);
    // Reconfiguration can put an opaque Spotify content layer above a
    // marker without changing the track, signature or frame.
    if (cell.subviews.lastObject != state.marker) [cell bringSubviewToFront:state.marker];
}

void EACRowWillReuse(id row) {
    [visibleRows removeObject:row];
    EACRowState *state = objc_getAssociatedObject(row, &rowKey);
    if (!state) return;
    [state clear];
    objc_setAssociatedObject(row, &rowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void EACRowLayout(id row) {
    UIView *cell = row;
    if (!cell.window || !rowSize(cell.bounds.size)) {
        EACRowWillReuse(cell);
        return;
    }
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
        UIWindow *window = live.window;
        if (!window.isKeyWindow || window.windowLevel != UIWindowLevelNormal ||
            ![window.windowScene.session.role isEqual:UIWindowSceneSessionRoleApplication] ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            skipRow(live)) return;
        decorate(live);
        // Initial layout may precede the asynchronous subtitle. Retry once
        // per reuse, even while the finger is tracking, without a new timer.
        if (!state.rechecked && !state.marker.superview) {
            state.rechecked = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                UIView *candidate = weak;
                if (candidate.window && objc_getAssociatedObject(candidate, &rowKey) == state)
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

static void styleList(UIScrollView *list) {
    NSArray *cells = [list isKindOfClass:UITableView.class] ?
        (NSArray *)((UITableView *)list).visibleCells : (NSArray *)((UICollectionView *)list).visibleCells;
    for (UIView *cell in cells) decorate(cell);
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
    self.caption.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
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
@property(nonatomic, strong) EACModeButton *button;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic) BOOL reading;
@property(nonatomic, copy) NSString *menuID;
@property(nonatomic) BOOL menuExcluded;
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
    if (!key) return modes;
    UIAction *toggle = [UIAction actionWithTitle:excluded ? @"Убрать из исключений" : @"Исключить этот трек"
        image:[UIImage systemImageNamed:excluded ? @"plus.circle" : @"minus.circle"]
        identifier:nil handler:^(__unused UIAction *action) {
        EACSetTrackExcluded(key, !excluded);
        [weak tick];
    }];
    return [UIMenu menuWithTitle:@"AntiCensor" children:@[toggle, modes]];
}

- (void)paint:(EACStatus)status track:(NSString *)key excluded:(BOOL)excluded {
    BOOL enabled = EACReplacementEnabled();
    NSString *text = @"Автоподмена", *symbol = @"waveform";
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
    }
    // Mini-player E is the catalog indicator. Reserve green for audio
    // actually being replaced, including after a pause or route change.
    self.mini.textColor = status.phase == EACReplacing ? color : accent();
    self.mini.accessibilityLabel = [@"AntiCensor · " stringByAppendingString:text];
    if (!self.button) self.button = [[EACModeButton alloc] initWithFrame:CGRectZero];
    if (!self.button.menu || self.button.selected != enabled || self.menuExcluded != excluded ||
        (self.menuID != key && ![self.menuID isEqual:key])) {
        self.menuID = key;
        self.menuExcluded = excluded;
        self.button.selected = enabled;
        self.button.menu = [self modeMenu:enabled track:key excluded:excluded];
    }
    if (![self.button.caption.text isEqual:text]) {
        self.button.caption.text = text;
        self.button.symbol.image = [UIImage systemImageNamed:symbol withConfiguration:
            [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]];
    }
    self.button.symbol.tintColor = color;
    self.button.accessibilityLabel = self.mini.accessibilityLabel;
}

- (void)showMini:(UIView *)bar {
    if (!bar) { [self.mini removeFromSuperview]; return; }
    CGRect cover = CGRectZero;
    NSMutableArray *nodes = [NSMutableArray arrayWithObject:bar];
    for (NSUInteger i = 0; i < nodes.count && i < 96; ++i) {
        UIView *v = nodes[i];
        if (!shown(v)) continue;
        CGRect f = [v convertRect:v.bounds toView:bar];
        if (f.size.width >= 24 && f.size.width <= 80 && fabs(f.size.height-f.size.width) <= 2 &&
            CGRectGetMinX(f) >= 0 && CGRectGetMidX(f) < bar.bounds.size.width/3 &&
            f.size.width > cover.size.width) cover = f;
        [nodes addObjectsFromArray:v.subviews];
    }
    if (CGRectIsEmpty(cover)) { [self.mini removeFromSuperview]; return; }
    place(self.mini, bar, CGRectMake(CGRectGetMaxX(cover)-15, CGRectGetMaxY(cover)-15, 16, 16));
    if (bar.subviews.lastObject != self.mini) [bar bringSubviewToFront:self.mini];
}

// The full player has a dedicated metadata controller, not a track row.
// Cover the stock E without touching Spotify's view or its constraints.
// Some layouts draw it inline or omit it. Use the mode button in that case.
- (void)showAvailability:(BOOL)available inInfo:(UIView *)info {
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
                    slot = frame;
                    break;
                }
            }
            [nodes addObjectsFromArray:v.subviews];
        }
    }
    if (CGRectIsEmpty(slot)) {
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
    CGFloat width = preferred;
    width = MIN(width, CGRectGetWidth(host.bounds)-32);
    if (art) width = MIN(width, CGRectGetWidth(b)-24);
    CGRect f = CGRectMake(CGRectGetMaxX(b)-width-12, CGRectGetMaxY(b)-50, width, 44);
    if (!art) {
        // Canvas / video mode: below the header, clear of the more button.
        while (host && host.bounds.size.height < 160) host = host.superview;
        if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
        b = [header convertRect:header.bounds toView:host];
        width = MIN(preferred, CGRectGetWidth(host.bounds)-32);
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
    UIView *bar = nil, *header = nil, *art = nil, *info = nil;
    NSMutableArray<UIScrollView *> *lists = [NSMutableArray array];
    NSMutableArray<UIView *> *nodes = [NSMutableArray arrayWithObject:window];
    // Spotify reuses UIKit views for multiple pages. Only consider visible
    // views in the foreground window, without forcing any controller to load.
    for (NSUInteger i = 0; i < nodes.count && i < 1800; ++i) {
        UIView *v = nodes[i];
        if (!shown(v) || v == self.button) continue;
        if ([v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class]) continue;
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
                continue;
            }
            for (UIView *row = v.superview; row; row = row.superview) {
                if (row.bounds.size.height > 138 || [row isKindOfClass:UIScrollView.class]) break;
                if (row.bounds.size.width >= 160 && row.bounds.size.height >= 30) {
                    decorate(row);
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
        if (named(v, "CoverArtTiltView") && v.bounds.size.width > 160) {
            for (UIView *parent = v.superview; parent; parent = parent.superview) {
                if (named(parent, "NowPlaying_") || named(parent.nextResponder, "NowPlaying_")) {
                    if (CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) art = v;
                    break;
                }
            }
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
    [self showPlayer:header artwork:art];
    if (indexForUI) {
        for (UIScrollView *list in lists) {
            if (list == bar || (bar && [list isDescendantOfView:bar]) || skipRow(list)) continue;
            styleList(list);
        }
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
            EACReadPlayerStatus(^(EACStatus status, NSString *key, bool excluded, bool available) {
                self.reading = NO;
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
