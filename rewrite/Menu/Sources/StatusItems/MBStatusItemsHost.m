/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBStatusItemsHost.h"
#import "MBStatusItemsLayout.h"
#import "MBBarMenuView.h"
#import "StatusBarHost.h"
#include <limits.h>
#include <stdlib.h>

/* The room at the bar's right end, as the bar controller keeps it. */
static const CGFloat MBStatusItemsEdgeMargin = 8.0;
/* The overflow item is sized like a short title rather than measured, so
   deciding what folds does not depend on its own outcome (as the old
   Menu). */
static const CGFloat MBOverflowWidth = 28.0;
/* Folders nested deeper than this are not searched: they are on a file
   system we do not control and may loop (Q369). */
static const NSUInteger MBSearchDepth = 3;
/* Written once the old menu extras' settings were moved (MBStatusItemsMigratedKeys). */
static NSString *const MBMovedKey = @"StatusItem Settings Moved";
/* Where the old Menu keeps its settings. */
static NSString *const MBOldMenuDomain = @"io.github.gershwin-desktop.Menu";

static NSArray *MBStatusItemsModes(void)
{
    return @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ];
}

/* A strip entry exactly as wide as its item asks; the theme draws it as
   it draws a title of the bar. */
@interface MBStatusItemCell : NSMenuItemCell
@property (nonatomic) CGFloat itemWidth;
@end

@implementation MBStatusItemCell

- (CGFloat)titleWidth
{
    CGFloat natural = [super titleWidth];
    if (_itemWidth < 0.0) {
        return natural;
    }
    CGFloat chrome = 2.0 * [[self menuView] horizontalEdgePadding];
    if ([self imageWidth] > 0.0) {
        chrome += [self imageWidth] + GSCellTextImageXDist;
    }
    return MAX(0.0, _itemWidth - chrome);
}

@end

/* The strip's menu view: a click on an item without a menu that wants
   its action on mouse down, or that only looks disabled (it still acts),
   is the item's at once; anything else is the theme's tracking, as for
   the titles. */
@interface MBStatusItemsMenuView : MBBarMenuView
@end

@implementation MBStatusItemsMenuView

- (void)mouseDown:(NSEvent *)event
{
    NSInteger index = [self indexOfItemAtPoint:[self convertPoint:[event locationInWindow]
                                                         fromView:nil]];
    id status = index >= 0 ? [[[self menu] itemAtIndex:index] representedObject] : nil;
    if ([status isKindOfClass:[NSStatusItem class]] && [status menu] == nil
        && (SBStatusItemActsOnMouseDown(status) || [[status button] appearsDisabled]
            || [event clickCount] > 1)) {
        SBStatusItemSendAction(status, [event clickCount]);
        return;
    }
    [super mouseDown:event];
}

@end

@interface MBStatusItemsStrip : NSView <MBBarTrailingView>
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) BOOL frozen;
@property (nonatomic, readonly) MBStatusItemsMenuView *menuView;
- (CGFloat)widthOfItem:(NSStatusItem *)item;
@end

@implementation MBStatusItemsStrip
{
    NSArray *_widths;
    /* The menu view's room left of its first item. */
    CGFloat _leading;
    NSUInteger _folded;
    BOOL _dirty;
}

- (BOOL)isOpaque
{
    return NO;
}

- (void)setItems:(NSArray *)items
{
    _items = [items copy];
    _dirty = YES;
}

- (CGFloat)widthOfItem:(NSStatusItem *)item
{
    NSUInteger index = [_items indexOfObjectIdenticalTo:item];
    return index < [_widths count] ? [_widths[index] doubleValue] : 0.0;
}

- (void)chooseItem:(NSMenuItem *)sender
{
    SBStatusItemSendAction([sender representedObject], 1);
}

- (NSMenuItem *)entryForItem:(NSStatusItem *)status
{
    NSStatusBarButton *button = [status button];
    NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:[button title] ?: @"" action:NULL
                                            keyEquivalent:@""];
    [entry setImage:[button image]];
    [entry setToolTip:[button toolTip]];
    [entry setEnabled:[button isEnabled] && ![button appearsDisabled]];
    [entry setRepresentedObject:status];
    [entry setTarget:self];
    [entry setAction:@selector(chooseItem:)];
    return entry;
}

/* Gives every status item's menu back before the strip is built again,
   with its supermenu cleared: the toolkit leaves it set, and a menu with a
   supermenu is refused by any other item (Q372). */
- (void)releaseMenusOf:(NSMenu *)menu
{
    for (NSMenuItem *entry in [menu itemArray]) {
        NSMenu *sub = [entry submenu];
        if (sub == nil) {
            continue;
        }
        if (![[entry representedObject] isKindOfClass:[NSStatusItem class]]) {
            [self releaseMenusOf:sub];
            continue;
        }
        [entry setSubmenu:nil];
        [sub setSupermenu:nil];
    }
}

- (void)attachMenuOf:(NSStatusItem *)status to:(NSMenuItem *)entry
{
    NSMenu *menu = [status menu];
    if (menu != nil && [menu supermenu] == nil) {
        [entry setSubmenu:menu];
    }
}

- (MBStatusItemsMenuView *)viewWithMenu:(NSMenu *)menu widths:(NSArray *)widths
{
    MBStatusItemsMenuView *view = [[MBStatusItemsMenuView alloc]
        initWithFrame:NSMakeRect(0, 0, 10000, NSHeight([self bounds]))];
    [view setHorizontal:YES];
    [view setMenu:menu];
    for (NSUInteger i = 0; i < [widths count]; i++) {
        MBStatusItemCell *cell = [[MBStatusItemCell alloc] init];
        [cell setItemWidth:[widths[i] doubleValue]];
        [view setMenuItemCell:cell forItemAtIndex:(NSInteger)i];
    }
    [view sizeToFit];
    return view;
}

- (CGFloat)requestedWidthOf:(NSStatusItem *)status
{
    CGFloat width = SBStatusItemRequestedWidth(status);
    if (width < 0.0 && [status view] != nil) {
        width = NSWidth([[status view] frame]);
    }
    return width;
}

/* Every item's width on the bar, measured in a strip of all of them. */
- (void)measure
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Status Items"];
    NSMutableArray *asked = [NSMutableArray array];
    for (NSStatusItem *status in _items) {
        [menu addItem:[self entryForItem:status]];
        [asked addObject:@([self requestedWidthOf:status])];
    }
    MBStatusItemsMenuView *view = [self viewWithMenu:menu widths:asked];
    NSMutableArray *widths = [NSMutableArray array];
    for (NSUInteger i = 0; i < [_items count]; i++) {
        [widths addObject:@(NSWidth([view rectOfItemAtIndex:(NSInteger)i]))];
    }
    _leading = [widths count] > 0 ? NSMinX([view rectOfItemAtIndex:0]) : 0.0;
    [view setMenu:nil];
    _widths = widths;
}

- (void)buildFolding:(NSUInteger)folded
{
    [self releaseMenusOf:[_menuView menu]];
    for (NSStatusItem *status in _items) {
        [[status view] removeFromSuperview];
    }
    [_menuView setMenu:nil];
    [_menuView removeFromSuperview];
    _menuView = nil;
    _folded = folded;
    if ([_items count] == 0) {
        return;
    }
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Status Items"];
    [menu setAutoenablesItems:NO];
    NSMutableArray *widths = [NSMutableArray array];
    if (folded > 0) {
        /* The folded items are offered in a menu of their own: those with
           a menu as its submenus, the others as items that act. */
        NSMenu *rest = [[NSMenu alloc] initWithTitle:@"Menu Bar Items"];
        [rest setAutoenablesItems:NO];
        for (NSUInteger i = 0; i < folded; i++) {
            NSStatusItem *status = _items[i];
            NSMenuItem *entry = [self entryForItem:status];
            if ([[entry title] length] == 0) {
                [entry setTitle:[status autosaveName]];
            }
            [self attachMenuOf:status to:entry];
            [rest addItem:entry];
        }
        NSMenuItem *overflow = [[NSMenuItem alloc] initWithTitle:@"«" action:NULL
                                                   keyEquivalent:@""];
        [overflow setSubmenu:rest];
        [menu addItem:overflow];
        [widths addObject:@(-1.0)];
    }
    for (NSUInteger i = folded; i < [_items count]; i++) {
        NSStatusItem *status = _items[i];
        NSMenuItem *entry = [self entryForItem:status];
        [self attachMenuOf:status to:entry];
        [menu addItem:entry];
        [widths addObject:@([self requestedWidthOf:status])];
    }
    _menuView = [self viewWithMenu:menu widths:widths];
    NSArray *entries = [menu itemArray];
    for (NSUInteger i = 0; i < [entries count]; i++) {
        NSView *custom = [[entries[i] representedObject] view];
        if (custom != nil) {
            [custom setFrame:[_menuView rectOfItemAtIndex:(NSInteger)i]];
            [_menuView addSubview:custom];
        }
    }
    [self addSubview:_menuView];
}

- (CGFloat)trailingWidthForBarWidth:(CGFloat)barWidth titleWidths:(NSArray *)titleWidths
{
    if (!_frozen) {
        if (_dirty) {
            [self measure];
        }
        /* The strip's own padding left of its first item counts as part of
           that item, as the old Menu measured it. */
        NSMutableArray *widths = [_widths mutableCopy];
        if ([widths count] > 0) {
            widths[0] = @([widths[0] doubleValue] + _leading);
        }
        NSUInteger folded = MBStatusItemsFoldCount(barWidth, MBStatusItemsEdgeMargin, titleWidths,
                                                   widths, MBOverflowWidth);
        if (_dirty || folded != _folded) {
            [self buildFolding:folded];
        }
        _dirty = NO;
    }
    NSInteger count = (NSInteger)[[[_menuView menu] itemArray] count];
    CGFloat width = count > 0 ? NSMaxX([_menuView rectOfItemAtIndex:count - 1]) : 0.0;
    [_menuView setFrame:NSMakeRect(0, 0, width, NSHeight([self bounds]))];
    return width;
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    [_menuView setFrame:NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))];
}

- (void)closeDropdown
{
    NSMenu *open = [[_menuView menu] attachedMenu];
    if (open != nil && [[open window] isVisible]) {
        [_menuView detachSubmenu];
    }
    [_menuView setHighlightedItemIndex:-1];
}

@end

@implementation MBStatusItemsHost
{
    MBBarController *_bar;
    MBStatusItemsStrip *_strip;
    NSMutableDictionary *_loaded;
    NSMutableArray *_instances;
    BOOL _scheduled;
    BOOL _tracking;
    BOOL _pending;
}

- (instancetype)initWithBar:(MBBarController *)bar
{
    self = [super init];
    if (self) {
        _bar = bar;
        _loaded = [NSMutableDictionary dictionary];
        _instances = [NSMutableArray array];
        _oldSettingsDomain = MBOldMenuDomain;
        _strip = [[MBStatusItemsStrip alloc] initWithFrame:NSMakeRect(0, 0, 0, 22)];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(barChanged:)
                   name:SBStatusBarDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(popUp:)
                   name:SBStatusItemPopUpMenuNotification object:nil];
        [nc addObserver:self selector:@selector(beganTracking:)
                   name:NSMenuDidBeginTrackingNotification object:nil];
        [nc addObserver:self selector:@selector(endedTracking:)
                   name:NSMenuDidEndTrackingNotification object:nil];
        [_bar setTrailingView:_strip];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSView<MBBarTrailingView> *)strip
{
    return _strip;
}

#pragma mark - Bundles

/* Bundles below folder, nested folders down to MBSearchDepth, each real
   folder once (Q369). */
static void MBCollectBundles(NSString *folder, NSUInteger depth, NSMutableSet *seen,
                             NSMutableArray *found)
{
    char real[PATH_MAX];
    if (depth > MBSearchDepth || realpath([folder fileSystemRepresentation], real) == NULL) {
        return;
    }
    NSString *key = [NSString stringWithUTF8String:real];
    if (key == nil || [seen containsObject:key]) {
        return;
    }
    [seen addObject:key];
    NSArray *names = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder
                                                                          error:NULL]
        sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *name in names) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        BOOL isFolder = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder]
            || !isFolder) {
            continue;
        }
        if ([[name pathExtension] isEqualToString:@"bundle"]) {
            [found addObject:path];
        } else {
            MBCollectBundles(path, depth + 1, seen, found);
        }
    }
}

- (NSArray *)bundlePaths
{
    NSMutableArray *found = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSSearchPathDomainMask domains[] = {NSSystemDomainMask, NSLocalDomainMask, NSUserDomainMask};
    for (int i = 0; i < 3; i++) {
        for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                                      domains[i], YES)) {
            MBCollectBundles([library stringByAppendingPathComponent:@"StatusItems"], 0, seen,
                             found);
        }
    }
    return found;
}

/* The old menu extras' order and choice, moved to the status items' keys
   once.  Read from the domain the old Menu saved them in, and from there
   only, so a list given on the command line moves nothing (Q368). */
- (void)moveOldSettingsForInstalled:(NSArray *)installed
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:MBMovedKey]) {
        return;
    }
    NSDictionary *old = [defaults persistentDomainForName:_oldSettingsDomain];
    NSDictionary *keys = MBStatusItemsMigratedKeys(old, installed);
    for (NSString *key in keys) {
        [defaults setObject:keys[key] forKey:key];
    }
    [defaults setBool:YES forKey:MBMovedKey];
    [defaults synchronize];
}

- (void)loadBundles
{
    /* Before anything is saved, the bundles' priorities give the first
       order: the lowest priority is loaded last and so stands leftmost
       (Q392). */
    NSMutableArray *bundles = [NSMutableArray array];
    NSMutableArray *installed = [NSMutableArray array];
    for (NSString *path in [self bundlePaths]) {
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        if (bundle != nil) {
            [bundles addObject:bundle];
            [installed addObject:[bundle bundleIdentifier] ?: [path lastPathComponent]];
        }
    }
    [self moveOldSettingsForInstalled:installed];
    NSArray *ordered = [bundles sortedArrayWithOptions:NSSortStable
                                       usingComparator:^NSComparisonResult(id a, id b) {
        id pa = [[a infoDictionary] objectForKey:@"GSMenuExtraPriority"] ?: @100;
        id pb = [[b infoDictionary] objectForKey:@"GSMenuExtraPriority"] ?: @100;
        return [@([pb integerValue]) compare:@([pa integerValue])];
    }];
    for (NSBundle *bundle in ordered) {
        [self loadBundleAtPath:[bundle bundlePath]];
    }
}

- (BOOL)loadBundleAtPath:(NSString *)path
{
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    NSString *identifier = [bundle bundleIdentifier] ?: [path lastPathComponent];
    if (bundle == nil || _loaded[identifier] != nil) {
        return NO;
    }
    _loaded[identifier] = path;
    /* The bundle's items are named after it, so its places and choices
       stay its own whatever else is loaded. */
    SBStatusBarSetNameScope(identifier);
    id instance = nil;
    @try {
        Class principal = [bundle principalClass];
        instance = principal != Nil ? [[principal alloc] init] : nil;
    } @catch (NSException *exception) {
        NSLog(@"Menu: the status item %@ failed to load: %@", path, exception);
    }
    SBStatusBarSetNameScope(nil);
    if (instance == nil) {
        return NO;
    }
    [_instances addObject:instance];
    return YES;
}

#pragma mark - Layout

- (void)barChanged:(NSNotification *)notification
{
    (void)notification;
    /* One layout per run loop pass, however many changes came in it. */
    if (!_scheduled) {
        _scheduled = YES;
        [self performSelector:@selector(layoutNow) withObject:nil afterDelay:0
                      inModes:MBStatusItemsModes()];
    }
}

- (NSArray *)orderedItems
{
    NSArray *items = SBStatusBarItems([NSStatusBar systemStatusBar]);
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    NSMutableDictionary *saved = [NSMutableDictionary dictionary];
    NSMutableArray *names = [NSMutableArray array];
    for (NSStatusItem *item in items) {
        NSString *name = SBStatusItemSavedName(item);
        byName[name] = item;
        [names addObject:name];
        NSNumber *place = SBStatusItemSavedPosition(item);
        if (place != nil) {
            saved[name] = place;
        }
    }
    NSDictionary *added = nil;
    NSArray *order = MBStatusItemsOrder(names, saved, &added);
    for (NSString *name in added) {
        SBStatusItemSavePosition(byName[name], [added[name] integerValue]);
    }
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *name in order) {
        [result addObject:byName[name]];
    }
    return result;
}

- (BOOL)shows:(NSStatusItem *)item
{
    NSArray *session = [[[NSUserDefaults standardUserDefaults]
        volatileDomainForName:NSArgumentDomain] objectForKey:@"GSMenuExtraEnabled"];
    return [item isVisible] && SBStatusItemRequestedWidth(item) != 0.0
           && MBStatusItemShownInSession(SBStatusItemSavedName(item), session);
}

- (void)layoutNow
{
    _scheduled = NO;
    if (_tracking) {
        /* An open menu of the strip is never rebuilt under the pointer
           (Q378); the change waits for it to close. */
        _pending = YES;
        return;
    }
    _pending = NO;
    NSMutableArray *shown = [NSMutableArray array];
    for (NSStatusItem *item in [self orderedItems]) {
        if ([self shows:item]) {
            [shown addObject:item];
        }
    }
    [_strip setItems:shown];
    [_bar layoutTrailingView];
}

#pragma mark - Menus

- (void)popUp:(NSNotification *)notification
{
    NSMenu *menu = [notification userInfo][SBStatusItemMenuKey];
    NSInteger index = -1;
    NSArray *entries = [[_strip.menuView menu] itemArray];
    for (NSUInteger i = 0; i < [entries count]; i++) {
        if ([entries[i] representedObject] == [notification object]) {
            index = (NSInteger)i;
        }
    }
    NSPoint at = index >= 0 ? [_strip.menuView rectOfItemAtIndex:index].origin : NSZeroPoint;
    if (_strip.menuView != nil && [menu supermenu] == nil) {
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(at.x, 0)
                                inView:_strip.menuView];
    }
}

- (void)beganTracking:(NSNotification *)notification
{
    if (_strip.menuView == nil || [notification object] != [_strip.menuView menu]) {
        return;
    }
    _tracking = YES;
    _strip.frozen = YES;
    if (_trackingChanged != nil) {
        _trackingChanged(YES);
    }
}

/* Posted inside the toolkit's tracking, with the strip's view still on
   the stack: the rest waits for the run loop. */
- (void)endedTracking:(NSNotification *)notification
{
    if (_tracking && [notification object] == [_strip.menuView menu]) {
        [self performSelector:@selector(trackingEnded) withObject:nil afterDelay:0
                      inModes:MBStatusItemsModes()];
    }
}

- (void)trackingEnded
{
    if (!_tracking) {
        return;
    }
    _tracking = NO;
    _strip.frozen = NO;
    /* The toolkit leaves a bar's first panel up (Q220). */
    [_strip closeDropdown];
    if (_trackingChanged != nil) {
        _trackingChanged(NO);
    }
    if (_pending) {
        [self layoutNow];
    }
}

#pragma mark - Inspector

- (NSArray *)inspectorItems
{
    NSMutableArray *result = [NSMutableArray array];
    for (NSStatusItem *item in [self orderedItems]) {
        [result addObject:@{@"identifier": SBStatusItemSavedName(item),
                            @"title": [[item button] title] ?: @"",
                            @"width": @([_strip widthOfItem:item]),
                            @"hidden": @(![self shows:item])}];
    }
    return result;
}

@end
