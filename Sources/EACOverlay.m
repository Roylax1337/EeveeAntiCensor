#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "EACNative.h"
#import "EACCatalog.h"

// No window, new gesture recognizers or interception of Spotify taps.
// All view access stays on main. The audio thread only publishes renderStamp.
static EACCatalog *indexForUI;
static NSCache<NSString *, NSNumber *> *rowMatches;
void EACDisplayCatalog(EACCatalog *index) {
    indexForUI = index;
    rowMatches = [NSCache new];
    rowMatches.countLimit = 1024;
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

static NSString *labelText(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) return stringValue(((UILabel *)v).text);
    if (!named(v, "Label") && !named(v, "TextView")) return nil;
    id text = property(v, @"text");
    if ([text isKindOfClass:NSArray.class] && [text count] <= 12) {
        NSMutableString *line = [NSMutableString string];
        for (id part in text) {
            NSString *chunk = stringValue(part) ?: stringValue(property(part, @"text"));
            if (chunk) [line appendString:chunk];
        }
        return stringValue(line);
    }
    return stringValue(text) ?: stringValue(v.accessibilityLabel);
}

static BOOL likedTitle(NSString *s) {
    if (!s.length) return NO;
    return [@[@"liked songs", @"любимые треки", @"любимые песни", @"мне нравится",
              @"понравившиеся", @"тебе понравилось", @"вподобані пісні"] containsObject:s.lowercaseString];
}

static NSString *modelID(id model) {
    id uri = stringValue(model) ?: property(model, @"URI") ?: property(model, @"uri") ?: property(model, @"trackURI");
    NSString *sid = EACRowID(stringValue(uri) ?: stringValue(property(uri, @"absoluteString")));
    if (sid) return sid;
    NSString *key = stringValue(property(model, @"trackIdentifier")) ?: stringValue(property(model, @"trackID"));
    return key.length == 22 ? EACRowID([@"spotify:track:" stringByAppendingString:key]) : nil;
}

static id itemForCell(UIView *cell) {
    if (![cell isKindOfClass:UITableViewCell.class] && ![cell isKindOfClass:UICollectionViewCell.class]) return nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UITableView.class]) {
            UITableView *table = (UITableView *)v;
            id source = table.dataSource;
            if (![source isKindOfClass:UITableViewDiffableDataSource.class]) return nil;
            NSIndexPath *path = [table indexPathForCell:(UITableViewCell *)cell];
            return path ? [(UITableViewDiffableDataSource *)source itemIdentifierForIndexPath:path] : nil;
        }
        if ([v isKindOfClass:UICollectionView.class]) {
            UICollectionView *list = (UICollectionView *)v;
            id source = list.dataSource;
            if (![source isKindOfClass:UICollectionViewDiffableDataSource.class]) return nil;
            NSIndexPath *path = [list indexPathForCell:(UICollectionViewCell *)cell];
            return path ? [(UICollectionViewDiffableDataSource *)source itemIdentifierForIndexPath:path] : nil;
        }
    }
    return nil;
}

static NSString *rowID(UIView *cell) {
    NSString *sid = modelID(cell) ?: modelID(property(cell, @"track"));
    if (sid) return sid;
    id model = property(cell, @"viewModel");
    sid = modelID(model) ?: modelID(property(model, @"track"));
    if (sid) return sid;
    id item = itemForCell(cell);
    return modelID(item) ?: modelID(property(item, @"track"));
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
@property(nonatomic, weak) EACCatalog *catalog;
@property(nonatomic, copy) NSArray *signature;
@property(nonatomic, strong) EACBadge *marker;
@property(nonatomic) BOOL matched;
@property(nonatomic) BOOL pending;
@end
@implementation EACRowState
@end

static char rowKey, likedKey;
static EACRowState *stateForRow(UIView *cell) {
    EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
    if (!state) {
        state = [EACRowState new];
        objc_setAssociatedObject(cell, &rowKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static BOOL rowSize(CGSize size) {
    return size.width >= 84 && size.height >= 30 && size.height <= 420;
}

static EACRowState *decorate(UIView *cell) {
    EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
    if (!rowSize(cell.bounds.size) || !shown(cell)) {
        [state.marker removeFromSuperview];
        return nil;
    }
    NSMutableArray *views = [NSMutableArray arrayWithObject:cell];
    NSMutableArray<UIView *> *labels = [NSMutableArray array];
    NSString *sid = nil;
    CGRect art = CGRectZero;
    CGFloat width = cell.bounds.size.width;
    BOOL card = cell.bounds.size.height > 138 || cell.bounds.size.height > .8 * width;
    BOOL trackRow = NO;
    for (NSUInteger i = 0; i < views.count && i < 96; ++i) {
        UIView *v = views[i];
        if (!shown(v)) continue;
        // A shelf can contain many independent tracks. Never combine their
        // text or copy the first child's ID onto the enclosing card.
        if (v != cell && ([v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class] ||
            [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class])) continue;
        NSString *identifier = stringValue(v.accessibilityIdentifier);
        if (!sid && [identifier containsString:@"track"]) sid = EACRowID(identifier);
        BOOL media = [identifier isEqual:@"TrackRowElement.Media"] || [identifier isEqual:@"Artwork.Row.Library"];
        if ([identifier hasPrefix:@"TrackRowElement."]) trackRow = YES;
        CGSize size = v.bounds.size;
        if (v != cell && size.width >= 24 && fabs(size.width-size.height) < 4 &&
            (media || [v isKindOfClass:UIImageView.class] || named(v, "Image") || named(v, "Artwork"))) {
            CGRect frame = [v convertRect:v.bounds toView:cell];
            BOOL aligned = card ? size.width >= width * .54 : CGRectGetMidX(frame) < width * .38;
            if ((media || aligned) && frame.size.width > art.size.width &&
                CGRectIntersectsRect(cell.bounds, frame)) art = frame;
        }
        if ([v isKindOfClass:UILabel.class] || named(v, "Label") || named(v, "TextView"))
            [labels addObject:v];
        else [views addObjectsFromArray:v.subviews];
    }
    if (!sid) sid = rowID(cell);
    [labels sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect x = [a convertRect:a.bounds toView:cell], y = [b convertRect:b.bounds toView:cell];
        CGFloat d = CGRectGetMidY(x) - CGRectGetMidY(y);
        if (!d) d = x.origin.x - y.origin.x;
        return d < 0 ? NSOrderedAscending : d > 0 ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *lines = [NSMutableArray array];
    CGRect explicit = CGRectZero, first = CGRectZero, rank = CGRectZero;
    for (UIView *v in labels) {
        NSString *line = labelText(v);
        if (!line) continue;
        CGRect frame = [v convertRect:v.bounds toView:cell];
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
        if (!lines.count) first = frame;
        if (![lines containsObject:line]) [lines addObject:line];
    }
    if (lines.count < 2) {
        NSString *spoken = stringValue(cell.accessibilityLabel);
        if ([spoken containsString:@", "] || [spoken containsString:@" • "] || [spoken containsString:@"\n"])
            [lines setArray:@[spoken]];
    }
    if ((!sid && !lines.count) || (card && !trackRow && !sid && CGRectIsEmpty(art))) {
        [state.marker removeFromSuperview];
        return nil;
    }
    if (!state) state = stateForRow(cell);
    NSArray *signature = @[sid ?: @"", [lines copy]];
    if (state.catalog != indexForUI || ![state.signature isEqual:signature]) {
        state.signature = signature;
        state.catalog = indexForUI;
        // A compact album row may expose the URI but omit the artist that
        // was available in search. Retain positive IDs for this catalog only.
        NSNumber *known = sid ? [rowMatches objectForKey:sid] : nil;
        if (!known) {
            NSString *key = [NSString stringWithFormat:@"%@\x1f%@", sid ?: @"", [lines componentsJoinedByString:@"\x1f"]];
            known = [rowMatches objectForKey:key];
            if (!known) {
                known = @([indexForUI matchRow:sid lines:lines] != nil);
                [rowMatches setObject:known forKey:key];
                if (sid && known.boolValue) [rowMatches setObject:known forKey:sid];
            }
        }
        state.matched = known.boolValue;
    } else if (sid && !state.matched && [rowMatches objectForKey:sid].boolValue) {
        state.matched = YES;
    }
    if (!state.matched) { [state.marker removeFromSuperview]; return state; }
    CGRect frame = CGRectZero;
    if (!CGRectIsEmpty(art)) {
        CGFloat side = card ? 18 : 15;
        CGFloat inset = card ? 6 : 1;
        frame = CGRectMake(CGRectGetMaxX(art)-side-inset, CGRectGetMaxY(art)-side-inset, side, side);
    } else if (!CGRectIsEmpty(explicit)) {
        frame = CGRectMake(CGRectGetMidX(explicit)-7, CGRectGetMidY(explicit)-7, 14, 14);
    } else if (CGRectGetMinX(first) >= CGRectGetMaxX(rank)+17) {
        frame = CGRectMake(CGRectGetMinX(first)-17, CGRectGetMidY(first)-7, 14, 14);
    } else if (!CGRectIsEmpty(first) && CGRectGetMaxX(first)+56 <= width) {
        frame = CGRectMake(CGRectGetMaxX(first)+4, CGRectGetMidY(first)-7, 14, 14);
    }
    if (CGRectIsEmpty(frame) || !CGRectContainsRect(cell.bounds, frame)) {
        [state.marker removeFromSuperview];
        return state;
    }
    if (!state.marker) {
        state.marker = badge(@"E");
        state.marker.backgroundColor = accent();
        state.marker.textColor = UIColor.blackColor;
    }
    place(state.marker, cell, frame);
    return state;
}

void EACRowWillReuse(id row) {
    EACRowState *state = objc_getAssociatedObject(row, &rowKey);
    if (!state) return;
    [state.marker removeFromSuperview];
    objc_setAssociatedObject(row, &rowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void countRow(UIScrollView *list, UIView *cell, EACRowState *row);

void EACRowLayout(id row) {
    UIView *cell = row;
    if (!indexForUI || !rowSize(cell.bounds.size)) {
        EACRowWillReuse(cell);
        return;
    }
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
        EACRowState *result = decorate(live);
        if (!result) return;
        for (UIView *parent = live.superview; parent; parent = parent.superview) {
            if ([parent isKindOfClass:UITableView.class] || [parent isKindOfClass:UICollectionView.class]) {
                countRow((UIScrollView *)parent, live, result);
                break;
            }
        }
    });
}

// A list can offer a complete local model, a diffable snapshot, or only
// visible rows. Track progress separately from matches. Never equate an
// opaque identifier or an unvisited row with a negative catalog result.
@interface EACLikes : NSObject
@property(nonatomic, weak) UIScrollView *list;
@property(nonatomic, weak) EACCatalog *catalog;
@property(nonatomic, weak) id source;
@property(nonatomic) NSInteger total;
@property(nonatomic, copy) NSArray<NSNumber *> *offsets;
@property(nonatomic, strong) EACMatchCount *counter;
@property(nonatomic, weak) UIView *title;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *fingerprints;
@property(nonatomic, copy) NSArray *items;
@property(nonatomic) NSUInteger cursor;
@property(nonatomic) BOOL attempted;
@property(nonatomic, strong) EACBadge *label;
@end

@implementation EACLikes
- (void)reset {
    self.counter = [[EACMatchCount alloc] initWithTotal:self.total];
    self.fingerprints = [NSMutableDictionary dictionary];
    self.attempted = NO;
    self.cursor = 0;
    self.items = nil;
}

- (void)scan {
    if (!self.list.window || self.catalog != indexForUI || !self.items ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        self.items = nil;
        self.attempted = NO;
        self.cursor = 0;
        return;
    }
    CFTimeInterval until = CACurrentMediaTime() + .002;
    while (self.cursor < self.items.count) @autoreleasepool {
        NSUInteger i = self.cursor++;
        if (![self.counter seenRow:i]) {
            id item = self.items[i];
            id track = property(item, @"track") ?: item;
            NSString *sid = modelID(track);
            NSString *title = stringValue(property(track, @"trackTitle")) ?: stringValue(property(track, @"title")) ?:
                              stringValue(property(track, @"name"));
            NSString *artist = stringValue(property(track, @"artistName")) ?: stringValue(property(track, @"subtitle"));
            NSMutableArray *lines = [NSMutableArray array];
            if (title) [lines addObject:title];
            if (artist) [lines addObject:artist];
            id artists = property(track, @"artists");
            if ([artists isKindOfClass:NSArray.class]) {
                for (id part in artists) {
                    NSString *name = stringValue(part) ?: stringValue(property(part, @"name"));
                    if (name) [lines addObject:name];
                    if (lines.count >= 16) break;
                }
            }
            BOOL match = [indexForUI matchRow:sid lines:lines] != nil;
            if (match || (title && lines.count >= 2)) [self.counter record:i matched:match];
        }
        if (CACurrentMediaTime() >= until) break;
    }
    if (self.cursor == self.items.count) { self.items = nil; return; }
    __weak EACLikes *weak = self;
    NSArray *expected = self.items;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (weak.items == expected) [weak scan];
    });
}

- (void)readModel:(UIViewController *)controller {
    if (self.attempted || !self.total || self.total > 20000 || self.list.dragging || self.list.decelerating) return;
    self.attempted = YES;
    for (id object in @[self.source ?: NSNull.null, controller ?: NSNull.null]) {
        id tracks = property(object, @"tracks");
        if (![tracks isKindOfClass:NSArray.class])
            tracks = property(property(object, @"viewModel"), @"tracks");
        if ([tracks isKindOfClass:NSArray.class] && [tracks count] == (NSUInteger)self.total) {
            self.items = tracks;
            break;
        }
    }
    if (!self.items) {
        // Foundation also declares -snapshot in newer SDKs. Resolve it
        // against the actual UIKit data source, keeping the weak source alive.
        id source = self.source;
        NSDiffableDataSourceSnapshot *snap = nil;
        if ([source isKindOfClass:UICollectionViewDiffableDataSource.class]) {
            snap = [(UICollectionViewDiffableDataSource *)source snapshot];
        } else if ([source isKindOfClass:UITableViewDiffableDataSource.class]) {
            snap = [(UITableViewDiffableDataSource *)source snapshot];
        }
        if (snap.numberOfItems == self.total) self.items = snap.itemIdentifiers;
    }
    if (self.items) [self scan];
}

- (void)displayAtTitle:(UIView *)title {
    if (!self.label) {
        self.label = badge(@"");
        self.label.layer.cornerRadius = 10;
    }
    self.title = title;
    self.label.text = self.counter.caption;
    self.label.accessibilityLabel = [NSString stringWithFormat:
        @"Есть версия без цензуры у %lu треков. Проверено %lu из %ld",
        (unsigned long)self.counter.matched, (unsigned long)self.counter.checked, (long)self.total];
    if (!title.superview) {
        // Some Spotify headers draw their title without a UILabel.
        // Keep the read-only badge inside the scrollable content.
        UIScrollView *list = self.list;
        CGFloat width = ceil(self.label.intrinsicContentSize.width) + 14;
        CGFloat top = MAX(0, -list.contentOffset.y - list.adjustedContentInset.top);
        place(self.label, list, CGRectMake(list.bounds.size.width - width - 18, top+8, width, 20));
        return;
    }
    CGFloat width = ceil(self.label.intrinsicContentSize.width) + 14;
    CGRect rect = title.frame;
    CGFloat right = CGRectGetWidth(title.superview.bounds) - 4;
    CGFloat end = rect.origin.x + MIN(rect.size.width, MAX(0, title.intrinsicContentSize.width));
    CGFloat y = CGRectGetMidY(rect) - 10;
    CGFloat x = end + 9;
    if (x + width > right) { x = MAX(0, right - width); y = CGRectGetMaxY(rect) + 2; }
    place(self.label, title.superview, CGRectMake(x, y, width, 20));
}
@end

static BOOL insideRow(UIView *view) {
    for (UIView *parent = view.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:UITableViewCell.class] || [parent isKindOfClass:UICollectionViewCell.class])
            return YES;
    }
    return NO;
}

static BOOL isLikedPage(UIViewController *controller) {
    for (UIViewController *vc = controller; vc; vc = vc.parentViewController) {
        NSString *uri = stringValue(property(vc, @"spt_pageURI"));
        if ([uri isEqual:@"spotify:collection:tracks"] || [uri hasSuffix:@":collection:tracks"]) return YES;
        if ([uri hasPrefix:@"spotify:playlist:"] || [uri hasPrefix:@"spotify:album:"]) return NO;
        if (likedTitle(vc.title) || likedTitle(vc.navigationItem.title)) return YES;
    }
    return NO;
}

static UIViewController *ownerOf(UIView *v) {
    for (UIResponder *r = v; r; r = r.nextResponder)
        if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    return nil;
}

static void countRow(UIScrollView *list, UIView *cell, EACRowState *row) {
    EACLikes *likes = objc_getAssociatedObject(list, &likedKey);
    if (!likes || likes.catalog != indexForUI) return;
    BOOL table = [list isKindOfClass:UITableView.class];
    UITableView *tv = (UITableView *)list;
    UICollectionView *cv = (UICollectionView *)list;
    if (likes.source != (table ? (id)tv.dataSource : (id)cv.dataSource)) return;
    NSIndexPath *path = table ? [tv indexPathForCell:(UITableViewCell *)cell] :
                                [cv indexPathForCell:(UICollectionViewCell *)cell];
    if (!path || (NSUInteger)path.section >= likes.offsets.count) return;
    NSUInteger position = likes.offsets[path.section].unsignedIntegerValue + path.item;
    NSArray *lines = row.signature.lastObject;
    if (!row.matched && lines.count < 2) return;
    NSString *sid = row.signature.firstObject;
    NSUInteger hash = sid.hash;
    if (!sid.length) for (NSString *line in lines) hash = hash * 31 + line.hash;
    NSNumber *fingerprint = @(hash);
    NSNumber *key = @(position);
    if (likes.fingerprints[key] && ![likes.fingerprints[key] isEqual:fingerprint]) [likes reset];
    likes.fingerprints[key] = fingerprint;
    if (row.matched || ![likes.counter seenRow:position]) {
        [likes.counter record:position matched:row.matched];
    }
}

static void styleList(UIScrollView *list, UIView *title) {
    BOOL table = [list isKindOfClass:UITableView.class];
    UITableView *tv = (UITableView *)list;
    UICollectionView *cv = (UICollectionView *)list;
    NSArray *cells = table ? (NSArray *)tv.visibleCells : (NSArray *)cv.visibleCells;
    EACLikes *likes = objc_getAssociatedObject(list, &likedKey);
    UIViewController *controller = ownerOf(list);
    if (!title && likes.title.window && likedTitle(labelText(likes.title))) title = likes.title;
    BOOL headerForList = title && ([title isDescendantOfView:list] || (controller && ownerOf(title) == controller));
    if (!headerForList) title = nil;
    BOOL kept = likes && list.contentOffset.y > 0 && !title;
    BOOL liked = list.bounds.size.height > list.window.bounds.size.height * .35 &&
                 (headerForList || isLikedPage(controller) || kept);
    if (!liked && likes) {
        [likes.label removeFromSuperview];
        objc_setAssociatedObject(list, &likedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        likes = nil;
    }
    if (liked && !likes) {
        likes = [EACLikes new];
        likes.list = list;
        objc_setAssociatedObject(list, &likedKey, likes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (likes) {
        NSInteger sections = table ? tv.numberOfSections : cv.numberOfSections;
        NSInteger total = 0;
        NSMutableArray *offsets = [NSMutableArray array];
        for (NSInteger i = 0; i < sections; ++i) {
            [offsets addObject:@(total)];
            total += table ? [tv numberOfRowsInSection:i] : [cv numberOfItemsInSection:i];
        }
        id source = table ? (id)tv.dataSource : (id)cv.dataSource;
        if (![likes.offsets isEqual:offsets] || likes.total != total || likes.catalog != indexForUI ||
            likes.source != source) {
            likes.total = total;
            likes.offsets = offsets;
            likes.catalog = indexForUI;
            likes.source = source;
            [likes reset];
        }
    }
    for (UIView *cell in cells) {
        EACRowState *row = decorate(cell);
        if (row && likes) countRow(list, cell, row);
    }
    if (likes) {
        [likes readModel:controller];
        [likes displayAtTitle:title];
    }
}

// The visible pill is 32 pt high. Its transparent margins keep a 44 pt
// touch target without occupying another row in Spotify's controls.
@interface EACModeButton : UIButton
@property(nonatomic, strong) UIView *pill;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic, strong) UIImageView *chevron;
@property(nonatomic, strong) UILabel *caption;
@end

@implementation EACModeButton
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.showsMenuAsPrimaryAction = YES;
    self.accessibilityHint = @"Выбрать источник звука для всех треков";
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
    self.symbol.frame = CGRectMake(12, 8, 16, 16);
    self.caption.frame = CGRectMake(35, 0, MAX(0, width-64), 32);
    self.chevron.frame = CGRectMake(width-21, 11, 10, 10);
}
@end

@interface EACOverlay : NSObject
@property(nonatomic, strong) EACBadge *mini;
@property(nonatomic, strong) EACModeButton *button;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic) BOOL reading;
@end

@implementation EACOverlay
- (void)selectMode:(BOOL)enabled {
    EACSetReplacementEnabled(enabled);
    [self tick];
}

- (UIMenu *)modeMenu:(BOOL)enabled {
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
    return [UIMenu menuWithTitle:@"Источник для всех треков" children:@[replace, spotify]];
}

- (void)paint:(EACStatus)status {
    BOOL enabled = EACReplacementEnabled();
    NSString *text = @"Автоподмена", *symbol = @"waveform";
    UIColor *color = [UIColor colorWithWhite:.82 alpha:1];
    if (!enabled) {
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
    self.mini.textColor = color;
    self.mini.accessibilityLabel = [@"AntiCensor · " stringByAppendingString:text];
    if (!self.button) self.button = [[EACModeButton alloc] initWithFrame:CGRectZero];
    if (!self.button.menu || self.button.selected != enabled) {
        self.button.selected = enabled;
        self.button.menu = [self modeMenu:enabled];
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
}

- (void)showPlayer:(UIView *)header artwork:(UIView *)art {
    // Use the nearest interactive parent so the badge can be tapped even
    // when the artwork itself is a non-interactive UIImageView.
    UIView *host = art ?: header;
    while (host && !host.userInteractionEnabled) host = host.superview;
    if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
    UIView *anchor = art ?: header;
    CGRect b = [anchor convertRect:anchor.bounds toView:host];
    CGFloat width = ceil(self.button.caption.intrinsicContentSize.width) + 65;
    width = MIN(width, CGRectGetWidth(host.bounds)-32);
    if (art) width = MIN(width, CGRectGetWidth(b)-24);
    CGRect f = CGRectMake(CGRectGetMaxX(b)-width-12, CGRectGetMaxY(b)-50, width, 44);
    if (!art) {
        // Canvas / video mode: below the header, clear of the more button.
        while (host && host.bounds.size.height < 160) host = host.superview;
        if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
        b = [header convertRect:header.bounds toView:host];
        width = MIN(ceil(self.button.caption.intrinsicContentSize.width)+65, CGRectGetWidth(host.bounds)-32);
        f = CGRectMake(CGRectGetMinX(host.bounds)+16, CGRectGetMaxY(b)+4, width, 44);
    }
    if (width < 96 || !CGRectContainsRect(host.bounds, f)) {
        [self.button removeFromSuperview];
        return;
    }
    place(self.button, host, f);
}

- (void)render:(EACStatus)status window:(UIWindow *)window {
    [self paint:status];
    UIView *bar = nil, *header = nil, *art = nil, *title = nil;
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
        if (indexForUI && [v.accessibilityIdentifier isEqual:@"TrackRowElement.Media"] &&
            !insideRow(v) && !skipRow(v)) {
            for (UIView *row = v.superview; row; row = row.superview) {
                if (row.bounds.size.height > 138) break;
                if (row.bounds.size.width >= 160 && row.bounds.size.height >= 30) {
                    decorate(row);
                    break;
                }
            }
        }
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)v;
            if (label.font.pointSize >= 17 && likedTitle(stringValue(label.text)) &&
                (label.font.pointSize >= 21 || !insideRow(v)) &&
                CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) title = v;
            continue;
        }
        UIResponder *controller = v.nextResponder;
        if ([controller isKindOfClass:UIViewController.class]) {
            if (named(controller, "EeveeSettings")) continue;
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
    [self showMini:bar];
    [self showPlayer:header artwork:art];
    if (indexForUI) {
        for (UIScrollView *list in lists) {
            if (list == bar || (bar && [list isDescendantOfView:bar]) || skipRow(list)) continue;
            styleList(list, title);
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
            EACReadStatus(^(EACStatus status) {
                self.reading = NO;
                UIWindow *live = screen;
                if (live.isKeyWindow && app.applicationState == UIApplicationStateActive && status.phase != EACConflict)
                    [self render:status window:live];
            });
            return;
        }
    }
}

- (void)start {
    if (self.timer) return;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:.55 repeats:YES block:^(__unused NSTimer *timer) {
        [self tick];
    }];
    self.timer.tolerance = .07;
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
