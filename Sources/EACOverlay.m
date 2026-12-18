#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "EACNative.h"
#import "EACCatalog.h"

// No window, new gesture recognizers or interception of Spotify taps.
// All view access stays on main. The audio thread only publishes renderStamp.
static EACCatalog *indexForUI;
void EACDisplayCatalog(EACCatalog *index) {
    indexForUI = index;
}

@interface EACBadge : UILabel
@end
@implementation EACBadge
@end

static UIColor *accent(void) {
    return [UIColor colorWithRed:1 green:.22 blue:.34 alpha:1];
}

static EACBadge *badge(NSString *text) {
    EACBadge *v = [EACBadge new];
    v.userInteractionEnabled = NO;
    v.text = text;
    v.font = [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy];
    v.textAlignment = NSTextAlignmentCenter;
    v.backgroundColor = [UIColor colorWithWhite:.035 alpha:.94];
    v.textColor = UIColor.whiteColor;
    v.layer.borderColor = accent().CGColor;
    v.layer.borderWidth = 1.5;
    v.layer.cornerRadius = 4;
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
    NSString *uri = stringValue(model) ?: stringValue(property(model, @"URI")) ?:
                    stringValue(property(model, @"uri")) ?: stringValue(property(model, @"trackURI"));
    return EACRowID(uri);
}

// Cache by cell contents, not by the cell's address. Reused rows can switch
// from a matching item to an unrelated one without changing the index path.
@interface EACRowState : NSObject
@property(nonatomic, weak) EACCatalog *catalog;
@property(nonatomic, copy) NSArray *signature;
@property(nonatomic, strong) EACBadge *marker;
@property(nonatomic) BOOL matched;
@end
@implementation EACRowState
@end

static char rowKey, likedKey;
static EACRowState *decorate(UIView *cell) {
    EACRowState *state = objc_getAssociatedObject(cell, &rowKey);
    if (cell.bounds.size.height > 138 || cell.bounds.size.height < 30 ||
        cell.bounds.size.width < 160 || !shown(cell)) {
        [state.marker removeFromSuperview];
        return nil;
    }
    NSMutableArray *views = [NSMutableArray arrayWithObject:cell];
    NSMutableArray<UIView *> *labels = [NSMutableArray array];
    NSString *sid = nil;
    CGRect art = CGRectZero;
    for (NSUInteger i = 0; i < views.count && i < 90; ++i) {
        UIView *v = views[i];
        if (!shown(v)) continue;
        NSString *identifier = stringValue(v.accessibilityIdentifier);
        if (!sid && [identifier containsString:@"track"]) sid = EACRowID(identifier);
        CGSize size = v.bounds.size;
        if (size.width >= 24 && size.width <= 100 && fabs(size.width-size.height) < 4) {
            CGRect frame = [v convertRect:v.bounds toView:cell];
            if (CGRectGetMidX(frame) < cell.bounds.size.width * .38 && size.width > art.size.width)
                art = frame;
        }
        if ([v isKindOfClass:UILabel.class] || named(v, "Label") || named(v, "TextView"))
            [labels addObject:v];
        else [views addObjectsFromArray:v.subviews];
    }
    if (!sid) sid = modelID(cell) ?: modelID(property(cell, @"track"));
    [labels sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect x = [a convertRect:a.bounds toView:cell], y = [b convertRect:b.bounds toView:cell];
        CGFloat d = CGRectGetMidY(x) - CGRectGetMidY(y);
        if (!d) d = x.origin.x - y.origin.x;
        return d < 0 ? NSOrderedAscending : d > 0 ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *lines = [NSMutableArray array];
    CGRect explicit = CGRectZero;
    for (UIView *v in labels) {
        NSString *line = labelText(v);
        if (!line) continue;
        CGRect frame = [v convertRect:v.bounds toView:cell];
        if ([line isEqual:@"E"] && frame.size.width <= 20) { explicit = frame; continue; }
        if (frame.origin.x < CGRectGetMaxX(art) - 3 || CGRectGetMinX(frame) > cell.bounds.size.width*.85) continue;
        if (![lines containsObject:line]) [lines addObject:line];
    }
    if (lines.count < 2) {
        NSString *spoken = stringValue(cell.accessibilityLabel);
        if ([spoken containsString:@", "]) [lines setArray:@[spoken]];
    }
    if (!sid && !lines.count) { [state.marker removeFromSuperview]; return nil; }
    if (!state) {
        state = [EACRowState new];
        objc_setAssociatedObject(cell, &rowKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSArray *signature = @[sid ?: @"", lines];
    if (state.catalog != indexForUI || ![state.signature isEqual:signature]) {
        state.signature = signature;
        state.catalog = indexForUI;
        state.matched = [indexForUI matchRow:sid lines:lines] != nil;
    }
    if (!state.matched) { [state.marker removeFromSuperview]; return state; }
    if (!state.marker) state.marker = badge(@"E");
    CGRect frame = !CGRectIsEmpty(explicit) ?
        CGRectMake(CGRectGetMidX(explicit)-8, CGRectGetMidY(explicit)-8, 16, 16) :
        !CGRectIsEmpty(art) ? CGRectMake(CGRectGetMaxX(art)-15, CGRectGetMaxY(art)-15, 17, 17) :
        CGRectMake(1, CGRectGetMidY(cell.bounds)-8, 15, 16);
    place(state.marker, cell, frame);
    return state;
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
    if (self.attempted || !self.total || self.total > 20000 || self.list.dragging) return;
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
    if (!self.label) self.label = badge(@"");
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
        if (!row || !likes) continue;
        NSIndexPath *path = table ? [tv indexPathForCell:(UITableViewCell *)cell] :
                                    [cv indexPathForCell:(UICollectionViewCell *)cell];
        if (!path || (NSUInteger)path.section >= likes.offsets.count) continue;
        NSUInteger position = likes.offsets[path.section].unsignedIntegerValue + path.item;
        NSArray *lines = row.signature.lastObject;
        if (!row.matched && lines.count < 2) continue;
        NSUInteger hash = [row.signature.firstObject hash];
        for (NSString *line in lines) hash = hash * 31 + line.hash;
        NSNumber *fingerprint = @(hash);
        NSNumber *key = @(position);
        if (likes.fingerprints[key] && ![likes.fingerprints[key] isEqual:fingerprint]) [likes reset];
        likes.fingerprints[key] = fingerprint;
        if (row.matched || ![likes.counter seenRow:position]) {
            [likes.counter record:position matched:row.matched];
        }
    }
    if (likes) {
        [likes readModel:controller];
        [likes displayAtTitle:title];
    }
}

@interface EACOverlay : NSObject
@property(nonatomic, strong) EACBadge *mini;
@property(nonatomic, strong) UIButton *button;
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
    UIAction *replace = [UIAction actionWithTitle:@"Подменять, если есть версия"
        image:[UIImage systemImageNamed:@"waveform"] identifier:nil handler:^(__unused UIAction *action) {
        [weak selectMode:YES];
    }];
    UIAction *spotify = [UIAction actionWithTitle:@"Всегда Spotify"
        image:[UIImage systemImageNamed:@"music.note"] identifier:nil handler:^(__unused UIAction *action) {
        [weak selectMode:NO];
    }];
    replace.state = enabled ? UIMenuElementStateOn : UIMenuElementStateOff;
    spotify.state = enabled ? UIMenuElementStateOff : UIMenuElementStateOn;
    return [UIMenu menuWithTitle:@"AntiCensor · Все треки" children:@[replace, spotify]];
}

- (void)paint:(EACStatus)status {
    BOOL enabled = EACReplacementEnabled();
    NSString *text = @"Авто";
    UIColor *color = UIColor.lightGrayColor;
    if (!enabled) text = @"Spotify";
    else if (status.phase == EACReplacing) {
        text = @"Подмена";
        color = [UIColor colorWithRed:.16 green:.9 blue:.44 alpha:1];
    } else if (status.phase == EACSyncing || status.phase == EACDownloading ||
               status.phase == EACWaitingAudio) {
        text = status.phase == EACDownloading ? @"Загрузка" : @"Синхр.";
        color = UIColor.systemTealColor;
    } else if (status.phase == EACMissing) text = @"Нет в базе";
    else if (status.phase == EACPaused) text = @"Пауза";
    else if (status.phase == EACDownloadFailed || status.phase == EACDecodeFailed ||
             status.phase == EACUnsupported || status.catalogCount < 0) {
        text = @"Ошибка";
        color = UIColor.systemOrangeColor;
    }
    if (!self.mini) self.mini = badge(@"E");
    self.mini.layer.borderColor = color.CGColor;
    self.mini.textColor = color;
    self.mini.accessibilityLabel = [@"AntiCensor · " stringByAppendingString:text];
    if (!self.button) {
        self.button = [UIButton buttonWithType:UIButtonTypeCustom];
        self.button.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
        self.button.backgroundColor = [UIColor colorWithWhite:.035 alpha:.91];
        self.button.layer.cornerRadius = 17;
        self.button.layer.borderWidth = 1;
        self.button.showsMenuAsPrimaryAction = YES;
        self.button.accessibilityHint = @"Выбрать источник звука для всех треков";
    }
    if (!self.button.menu || self.button.selected != enabled) {
        self.button.selected = enabled;
        self.button.menu = [self modeMenu:enabled];
    }
    self.button.layer.borderColor = color.CGColor;
    [self.button setTitleColor:color forState:UIControlStateNormal];
    NSString *caption = [NSString stringWithFormat:@"E  %@  ▾", text];
    if (![self.button.currentTitle isEqual:caption]) [self.button setTitle:caption forState:UIControlStateNormal];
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
    CGFloat x = CGRectIsEmpty(cover) ? 12 : CGRectGetMaxX(cover)-14;
    CGFloat y = CGRectIsEmpty(cover) ? CGRectGetMidY(bar.bounds)-8 : CGRectGetMaxY(cover)-15;
    place(self.mini, bar, CGRectMake(x, y, 17, 17));
}

- (void)showPlayer:(UIView *)header artwork:(UIView *)art {
    // Use the nearest interactive parent so the badge can be tapped even
    // when the artwork itself is a non-interactive UIImageView.
    UIView *host = art ?: header;
    while (host && !host.userInteractionEnabled) host = host.superview;
    if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
    UIView *anchor = art ?: header;
    CGRect b = [anchor convertRect:anchor.bounds toView:host];
    CGRect f = CGRectMake(CGRectGetMaxX(b)-124, CGRectGetMaxY(b)-54, 108, 40);
    if (!art) {
        // Canvas / video mode: below the header, clear of the more button.
        while (host && host.bounds.size.height < 160) host = host.superview;
        if (!host || [host isKindOfClass:UIWindow.class]) { [self.button removeFromSuperview]; return; }
        b = [header convertRect:header.bounds toView:host];
        f = CGRectMake(CGRectGetMinX(b)+16, CGRectGetMaxY(b)+4, 108, 40);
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
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)v;
            if (label.font.pointSize >= 17 && likedTitle(stringValue(label.text)) &&
                (label.font.pointSize >= 21 || !insideRow(v)) &&
                CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) title = v;
            continue;
        }
        UIResponder *controller = v.nextResponder;
        if ([controller isKindOfClass:UIViewController.class]) {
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
            if (v.bounds.size.width >= 200 && v.bounds.size.height >= 60 &&
                CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window]))
                [lists addObject:(UIScrollView *)v];
        }
        [nodes addObjectsFromArray:v.subviews];
    }
    [self showMini:bar];
    [self showPlayer:header artwork:art];
    if (indexForUI) {
        for (UIScrollView *list in lists) {
            if (list == bar || (bar && [list isDescendantOfView:bar]) || named(list, "NowPlaying_")) continue;
            [self update:list title:title];
        }
    }
}

- (void)update:(UIScrollView *)list title:(UIView *)title {
    if (list.decelerating || list.dragging) return;
    styleList(list, title);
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
