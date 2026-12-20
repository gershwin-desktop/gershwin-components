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
#include <math.h>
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
/* What the Menu preference pane posts after it changed the enabled items
   (Q377). */
static NSString *const MBItemsChangedNotification = @"io.github.gershwin-desktop.Menu.ExtrasChanged";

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

/* Each rep tinted by itself, so the icon stays sharp at every scale. */
static NSImage *MBTintedImage(NSImage *image, NSColor *color)
{
    NSColor *rgb = [color colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    NSImage *tinted = [[NSImage alloc] initWithSize:[image size]];
    for (NSBitmapImageRep *source in [NSBitmapImageRep imageRepsWithData:[image TIFFRepresentation]]) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:[source pixelsWide]
                          pixelsHigh:[source pixelsHigh] bitsPerSample:8 samplesPerPixel:4
                            hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                         bytesPerRow:0 bitsPerPixel:0];
        for (NSInteger y = 0; y < [source pixelsHigh]; y++) {
            for (NSInteger x = 0; x < [source pixelsWide]; x++) {
                CGFloat alpha = [[source colorAtX:x y:y] alphaComponent];
                [rep setColor:[rgb colorWithAlphaComponent:[rgb alphaComponent] * alpha] atX:x y:y];
            }
        }
        [rep setSize:[source size]];
        [tinted addRepresentation:rep];
    }
    return tinted;
}

/* A highlighted item shows its alternate image, else its image in the
   theme's highlighted text color (Q363).  Only named images are tinted
   (cached by name): those are the monochrome icons items register; an
   application's icon would flatten to a silhouette.  The theme draws the
   entry's image itself, so the entry (ours, made per build) carries the
   image the highlight needs. */
- (void)setHighlighted:(BOOL)flag
{
    static NSMutableDictionary *tinted;
    [super setHighlighted:flag];
    NSMenuItem *entry = [self menuItem];
    id status = [entry representedObject];
    if (![status isKindOfClass:[NSStatusItem class]]) {
        return;
    }
    NSImage *image = [[status button] image];
    NSString *name = [image name];
    if (flag && [[status button] alternateImage] != nil) {
        image = [[status button] alternateImage];
    } else if (flag && name != nil) {
        tinted = tinted ?: [NSMutableDictionary dictionary];
        if (tinted[name] == nil) {
            tinted[name] = MBTintedImage(image, [NSColor selectedMenuItemTextColor]);
        }
        image = tinted[name];
    }
    if ([entry image] != image) {
        [entry setImage:image];
    }
}

@end

/* Tells a status item's menu delegate that its menu opens or closes: the
   toolkit sends neither for a menu of a horizontal menu view, and items
   read their values then (the documented interface promises both). */
static void MBTellMenuDelegate(NSMenu *menu, BOOL opens)
{
    id<NSMenuDelegate> delegate = [menu delegate];
    if (opens && [delegate respondsToSelector:@selector(menuWillOpen:)]) {
        [delegate menuWillOpen:menu];
    } else if (!opens && [delegate respondsToSelector:@selector(menuDidClose:)]) {
        [delegate menuDidClose:menu];
    }
}

/* The strip's menu view: a click on an item without a menu that wants
   its action on mouse down, or that only looks disabled (it still acts),
   is the item's at once; anything else is the theme's tracking, as for
   the titles. */
@interface MBStatusItemsMenuView : MBBarMenuView
/* The person dropped a Command-dragged item right before another, or
   after one, or off the bar. */
@property (nonatomic, copy) void (^dropped)(NSStatusItem *item, NSStatusItem *before,
                                            NSStatusItem *after, BOOL off);
- (CGFloat)restingXOfItemAtIndex:(NSInteger)index;
- (NSRect)restingRectOfItemAtIndex:(NSInteger)index;
- (CGFloat)slideStartOfItemAtIndex:(NSInteger)index;
@property (nonatomic, readonly) NSDate *slideBegan;
- (void)slideFrom:(NSArray *)starts began:(NSDate *)began;
- (void)stopSlide;
- (void)statusMenuClosed;
/* While a Command-drag runs the strip is not built again: the dragged
   entry belongs to this view. */
@property (nonatomic, readonly, getter=isDragging) BOOL dragging;
@end

@implementation MBStatusItemsMenuView
{
    NSArray *_starts;
    NSTimer *_slideTimer;
    NSInteger _dragged;
    CGFloat _dragOffset;
    /* The status item menu hanging open off this view. */
    NSMenu *_opened;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _dragged = -1;
    }
    return self;
}

- (NSRect)restingRectOfItemAtIndex:(NSInteger)index
{
    return [super rectOfItemAtIndex:index];
}

- (CGFloat)restingXOfItemAtIndex:(NSInteger)index
{
    return [self convertPoint:[self restingRectOfItemAtIndex:index].origin toView:nil].x;
}

- (CGFloat)slideStartOfItemAtIndex:(NSInteger)index
{
    return _slideTimer != nil && index >= 0 && (NSUInteger)index < [_starts count]
               ? [_starts[(NSUInteger)index] doubleValue] : 0.0;
}

/* Drawing and hit testing see an item where its slide or the drag has
   got it, not where it rests. */
- (NSRect)rectOfItemAtIndex:(NSInteger)index
{
    NSRect rect = [super rectOfItemAtIndex:index];
    rect.origin.x += [self slideStartOfItemAtIndex:index]
                     * MBStatusItemsSlideRemaining(-[_slideBegan timeIntervalSinceNow]);
    if (index == _dragged) {
        rect.origin.x += _dragOffset;
    }
    return rect;
}

/* The slide's frames run in every mode a menu or a drag tracks in, and
   only while a slide runs (ARCHITECTURE "Timers"). */
- (void)slideFrom:(NSArray *)starts began:(NSDate *)began
{
    _starts = [starts copy];
    _slideBegan = began;
    if (_slideTimer == nil) {
        _slideTimer = [NSTimer timerWithTimeInterval:1.0 / 60.0 target:self
                                            selector:@selector(slideTick:) userInfo:nil
                                             repeats:YES];
        for (NSString *mode in MBStatusItemsModes()) {
            [[NSRunLoop currentRunLoop] addTimer:_slideTimer forMode:mode];
        }
    }
    [self setNeedsDisplay:YES];
}

- (void)slideTick:(NSTimer *)timer
{
    (void)timer;
    if (-[_slideBegan timeIntervalSinceNow] >= MBStatusItemsSlideDuration) {
        [self stopSlide];
    }
    [self setNeedsDisplay:YES];
}

- (void)stopSlide
{
    [_slideTimer invalidate];
    _slideTimer = nil;
    _slideBegan = nil;
}

- (void)attachSubmenuForItemAtIndex:(NSInteger)index
{
    NSArray *entries = [[self menu] itemArray];
    NSMenuItem *entry = index >= 0 && (NSUInteger)index < [entries count] ? entries[index] : nil;
    NSMenu *sub = [entry submenu];
    if (sub != _opened) {
        [self statusMenuClosed];
        if ([[entry representedObject] isKindOfClass:[NSStatusItem class]] && sub != nil) {
            _opened = sub;
            MBTellMenuDelegate(sub, YES);
        }
    }
    [super attachSubmenuForItemAtIndex:index];
}

- (void)detachSubmenu
{
    [super detachSubmenu];
    [self statusMenuClosed];
}

- (void)statusMenuClosed
{
    NSMenu *closed = _opened;
    _opened = nil;
    if (closed != nil) {
        MBTellMenuDelegate(closed, NO);
    }
}

/* Command-drag (STATUS-ITEMS.md "Reordering and removing"): the item
   follows the pointer along the bar until the button goes up; where it
   is then decides its new place, or its removal off the bar. */
- (void)dragItemAtIndex:(NSInteger)index from:(NSEvent *)event
{
    CGFloat startX = [event locationInWindow].x;
    NSEvent *current = event;
    _dragged = index;
    _dragging = YES;
    while ([current type] != NSLeftMouseUp) {
        current = [NSApp nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                     untilDate:[NSDate distantFuture]
                                        inMode:NSEventTrackingRunLoopMode dequeue:YES];
        _dragOffset = [current locationInWindow].x - startX;
        [self setNeedsDisplay:YES];
        [[self window] displayIfNeeded];
    }
    NSArray *entries = [[self menu] itemArray];
    CGFloat center = NSMidX([self restingRectOfItemAtIndex:index]) + _dragOffset;
    NSMutableArray *others = [NSMutableArray array];
    NSMutableArray *centers = [NSMutableArray array];
    for (NSUInteger i = 0; i < [entries count]; i++) {
        id status = [entries[i] representedObject];
        if ((NSInteger)i != index && [status isKindOfClass:[NSStatusItem class]]) {
            [others addObject:status];
            [centers addObject:@(NSMidX([self restingRectOfItemAtIndex:(NSInteger)i]))];
        }
    }
    NSUInteger slot = MBStatusItemsDropSlot(centers, center);
    BOOL off = MBStatusItemsDraggedOff([current locationInWindow].y, NSHeight([self bounds]));
    _dragging = NO;
    if (_dropped != nil) {
        _dropped([entries[(NSUInteger)index] representedObject],
                 slot < [others count] ? others[slot] : nil, [others lastObject], off);
    }
    _dragged = -1;
    _dragOffset = 0.0;
}

- (void)mouseDown:(NSEvent *)event
{
    NSInteger index = [self indexOfItemAtPoint:[self convertPoint:[event locationInWindow]
                                                         fromView:nil]];
    id status = index >= 0 ? [[[self menu] itemAtIndex:index] representedObject] : nil;
    if ([status isKindOfClass:[NSStatusItem class]]
        && ([event modifierFlags] & NSCommandKeyMask) != 0) {
        [self dragItemAtIndex:index from:event];
        return;
    }
    if ([status isKindOfClass:[NSStatusItem class]] && [status menu] == nil) {
        if (!SBStatusItemActsOnMouseDown(status) && ![[status button] appearsDisabled]
            && [event clickCount] == 1 && ![self releasedOverItemAtIndex:index]) {
            return;
        }
        SBStatusItemSendAction(status, [event clickCount]);
        return;
    }
    [super mouseDown:event];
}

/* An item without a menu acts when the button goes up over it.  The
   theme's tracking would keep a quick click's title highlighted until the
   next click, as for a title whose menu stays open, so the item waits for
   the release itself. */
- (BOOL)releasedOverItemAtIndex:(NSInteger)index
{
    [self setHighlightedItemIndex:index];
    [[self window] displayIfNeeded];
    NSEvent *up = [NSApp nextEventMatchingMask:NSLeftMouseUpMask untilDate:[NSDate distantFuture]
                                        inMode:NSEventTrackingRunLoopMode dequeue:YES];
    [self setHighlightedItemIndex:-1];
    [[self window] displayIfNeeded];
    return [self indexOfItemAtPoint:[self convertPoint:[up locationInWindow] fromView:nil]] == index;
}

- (NSStatusItem *)itemAt:(NSEvent *)event
{
    NSInteger index = [self indexOfItemAtPoint:[self convertPoint:[event locationInWindow]
                                                         fromView:nil]];
    id status = index >= 0 ? [[[self menu] itemAtIndex:index] representedObject] : nil;
    return [status isKindOfClass:[NSStatusItem class]] ? status : nil;
}

/* The other buttons act for an item that asked for them
   (-sendActionOn:); the action reads the event to tell them apart. */
- (void)otherButtonDown:(NSEvent *)event mask:(NSInteger)mask
{
    NSStatusItem *status = [self itemAt:event];
    if (status == nil) {
        return;
    }
    /* -sendActionOn: answers the mask it replaces; the item keeps it. */
    NSInteger asked = [status sendActionOn:0];
    [status sendActionOn:asked];
    if ((asked & mask) != 0) {
        SBStatusItemSendAction(status, 1);
    }
}

/* The right button opens an item's menu as the left one does. */
- (void)rightMouseDown:(NSEvent *)event
{
    if ([[self itemAt:event] menu] == nil) {
        [self otherButtonDown:event mask:NSRightMouseDownMask];
        return;
    }
    [self mouseDown:[NSEvent mouseEventWithType:NSLeftMouseDown
                                       location:[event locationInWindow]
                                  modifierFlags:[event modifierFlags]
                                      timestamp:[event timestamp]
                                   windowNumber:[event windowNumber]
                                        context:[event context]
                                    eventNumber:[event eventNumber]
                                     clickCount:1
                                       pressure:1.0]];
}

- (void)otherMouseDown:(NSEvent *)event
{
    [self otherButtonDown:event mask:NSOtherMouseDownMask];
}

/* The wheel goes to an item whose target takes it (the tray's items,
   MBTrayHost). */
- (void)scrollWheel:(NSEvent *)event
{
    NSStatusItem *status = [self itemAt:event];
    if ([[status target] respondsToSelector:@selector(statusItem:scrollWheel:)]) {
        [[status target] performSelector:@selector(statusItem:scrollWheel:) withObject:status
                              withObject:event];
    }
}

@end

@interface MBStatusItemsStrip : NSView <MBBarTrailingView>
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) BOOL frozen;
@property (nonatomic, readonly) MBStatusItemsMenuView *menuView;
@property (nonatomic, copy) void (^dropped)(NSStatusItem *item, NSStatusItem *before,
                                            NSStatusItem *after, BOOL off);
- (CGFloat)widthOfItem:(NSStatusItem *)item;
@end

@implementation MBStatusItemsStrip
{
    NSArray *_widths;
    /* The menu view's room left of its first item. */
    CGFloat _leading;
    NSUInteger _folded;
    BOOL _dirty;
    /* Where the items were before the strip was built again, so they can
       slide from there to their new places (Q386). */
    NSMapTable *_before;
    NSDate *_beganBefore;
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

/* Each shown item's resting x in the window, how far off it the item is
   drawn now (a slide or the drag), and its running slide's start. */
- (void)rememberPlaces
{
    _before = [NSMapTable mapTableWithKeyOptions:NSMapTableObjectPointerPersonality
                                    valueOptions:NSMapTableStrongMemory];
    _beganBefore = [_menuView slideBegan];
    NSArray *entries = [[_menuView menu] itemArray];
    for (NSUInteger i = 0; i < [entries count]; i++) {
        id status = [entries[i] representedObject];
        if ([status isKindOfClass:[NSStatusItem class]]) {
            CGFloat resting = [_menuView restingXOfItemAtIndex:(NSInteger)i];
            CGFloat shown = [_menuView convertPoint:[_menuView rectOfItemAtIndex:(NSInteger)i].origin
                                             toView:nil].x;
            [_before setObject:@[ @(resting), @(shown - resting),
                                  @([_menuView slideStartOfItemAtIndex:(NSInteger)i]) ]
                        forKey:status];
        }
    }
}

/* Every item whose place moved slides there from where it was drawn; a
   build that moved nothing leaves a running slide as it was, since
   starting it again from where the items got to would stutter. */
- (void)slideFromRememberedPlaces
{
    NSArray *entries = [[_menuView menu] itemArray];
    NSMutableArray *starts = [NSMutableArray array];
    NSMutableArray *running = [NSMutableArray array];
    BOOL moved = NO;
    for (NSUInteger i = 0; i < [entries count]; i++) {
        NSArray *was = [_before objectForKey:[entries[i] representedObject]];
        CGFloat delta = [was[0] doubleValue] - [_menuView restingXOfItemAtIndex:(NSInteger)i];
        moved = moved || (was != nil && fabs(delta) >= 0.5);
        [starts addObject:@(was != nil ? delta + [was[1] doubleValue] : 0.0)];
        [running addObject:was != nil ? was[2] : @0];
    }
    _before = nil;
    if (moved) {
        [_menuView slideFrom:starts began:[NSDate date]];
    } else if (_beganBefore != nil) {
        [_menuView slideFrom:running began:_beganBefore];
    }
}

- (void)buildFolding:(NSUInteger)folded
{
    if (_menuView != nil) {
        [self rememberPlaces];
    }
    [_menuView statusMenuClosed];
    [_menuView stopSlide];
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
    [_menuView setDropped:_dropped];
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
    if (!_frozen && ![_menuView isDragging]) {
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
    CGFloat width = count > 0 ? NSMaxX([_menuView restingRectOfItemAtIndex:count - 1]) : 0.0;
    [_menuView setFrame:NSMakeRect(0, 0, width, NSHeight([self bounds]))];
    return width;
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    [_menuView setFrame:NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))];
    if (_before != nil) {
        [self slideFromRememberedPlaces];
    }
}

- (void)closeDropdown
{
    NSMenu *open = [[_menuView menu] attachedMenu];
    if (open != nil && [[open window] isVisible]) {
        [_menuView detachSubmenu];
    }
    [_menuView statusMenuClosed];
    [_menuView setHighlightedItemIndex:-1];
}

@end

@implementation MBStatusItemsHost
{
    MBBarController *_bar;
    MBStatusItemsStrip *_strip;
    NSMutableDictionary *_loaded;
    NSMutableDictionary *_instances;
    /* Every installed bundle (identifier -> path), in loading order. */
    NSArray *_installed;
    NSDictionary *_paths;
    NSMenu *_poppedUp;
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
        _instances = [NSMutableDictionary dictionary];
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
        [[NSDistributedNotificationCenter defaultCenter]
            addObserver:self selector:@selector(itemsChangedElsewhere:)
                   name:MBItemsChangedNotification object:nil];
        __weak MBStatusItemsHost *weakSelf = self;
        _strip.dropped = ^(NSStatusItem *item, NSStatusItem *before, NSStatusItem *after, BOOL off) {
            [weakSelf dropped:item before:before after:after off:off];
        };
        [_bar setTrailingView:_strip];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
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
   once, by whichever Menu starts first.  Read from the domain the old Menu
   saved them in, and from there only, so a list given on the command line
   moves nothing (Q368); a status item key already saved stays as it is. */
- (void)moveOldSettingsForInstalled:(NSArray *)installed
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:MBMovedKey]) {
        return;
    }
    NSDictionary *old = [defaults persistentDomainForName:_oldSettingsDomain];
    NSDictionary *keys = MBStatusItemsMigratedKeys(old, installed);
    for (NSString *key in keys) {
        if ([defaults objectForKey:key] == nil) {
            [defaults setObject:keys[key] forKey:key];
        }
    }
    [defaults setBool:YES forKey:MBMovedKey];
    [defaults synchronize];
}

/* The installed bundles, the lowest priority last: before anything is
   saved, the loading order gives the first order, so it stands leftmost
   (Q392). */
- (void)findBundles
{
    NSMutableArray *bundles = [NSMutableArray array];
    for (NSString *path in [self bundlePaths]) {
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        if (bundle != nil) {
            [bundles addObject:bundle];
        }
    }
    NSArray *ordered = [bundles sortedArrayWithOptions:NSSortStable
                                       usingComparator:^NSComparisonResult(id a, id b) {
        id pa = [[a infoDictionary] objectForKey:@"GSMenuExtraPriority"] ?: @100;
        id pb = [[b infoDictionary] objectForKey:@"GSMenuExtraPriority"] ?: @100;
        return [@([pb integerValue]) compare:@([pa integerValue])];
    }];
    NSMutableArray *installed = [NSMutableArray array];
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    for (NSBundle *bundle in ordered) {
        NSString *identifier = [bundle bundleIdentifier] ?: [[bundle bundlePath] lastPathComponent];
        if (paths[identifier] == nil) {
            [installed addObject:identifier];
            paths[identifier] = [bundle bundlePath];
        }
    }
    _installed = installed;
    _paths = paths;
}

- (NSArray *)sessionList
{
    return [[[NSUserDefaults standardUserDefaults] volatileDomainForName:NSArgumentDomain]
        objectForKey:@"GSMenuExtraEnabled"];
}

/* Every bundle is loaded, its item hidden or not, as the old Menu does:
   a bundle may serve more than its item (the notifications server runs
   while the bell is hidden).  A hidden item costs no refresh, since the
   refresh follows `visible`. */
- (void)loadNewBundles
{
    for (NSString *identifier in _installed) {
        if (_loaded[identifier] == nil) {
            [self loadBundleAtPath:_paths[identifier]];
        }
    }
}

- (void)loadBundles
{
    [self findBundles];
    [self moveOldSettingsForInstalled:_installed];
    [self loadNewBundles];
}

static BOOL MBItemOfBundle(NSStatusItem *item, NSString *identifier)
{
    NSString *name = SBStatusItemSavedName(item);
    return [name isEqualToString:identifier]
           || [name hasPrefix:[identifier stringByAppendingString:@" Item-"]];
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
    _instances[identifier] = instance;
    /* Menu's own items can be taken off the bar by the person, as every
       item the pane lists can be unticked there; the pane brings them
       back.  A program's items keep the behavior it chose. */
    for (NSStatusItem *item in SBStatusBarItems([NSStatusBar systemStatusBar])) {
        if (MBItemOfBundle(item, identifier)) {
            [item setBehavior:[item behavior] | NSStatusItemBehaviorRemovalAllowed];
        }
    }
    return YES;
}

#pragma mark - Changes made elsewhere

/* The Menu preference pane wrote the enabled items (still as the old
   menu extras' list) and posted its notification (Q377).  GNUstep caches
   defaults per process, so they are read afresh first.  The folders are
   searched again too (Q382): no poll, this is when bundles come or go. */
- (void)itemsChangedElsewhere:(NSNotification *)notification
{
    (void)notification;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    [self findBundles];
    /* A bundle gone only takes its items off the bar: its code stays
       loaded, as GNUstep cannot unload it (Q383). */
    for (NSString *identifier in [_loaded allKeys]) {
        if (_paths[identifier] != nil) {
            continue;
        }
        for (NSStatusItem *item in SBStatusBarItems([NSStatusBar systemStatusBar])) {
            if (MBItemOfBundle(item, identifier)) {
                [[NSStatusBar systemStatusBar] removeStatusItem:item];
            }
        }
        [_loaded removeObjectForKey:identifier];
        [_instances removeObjectForKey:identifier];
    }
    id enabled = [[defaults persistentDomainForName:_oldSettingsDomain] objectForKey:@"GSMenuExtraEnabled"];
    NSDictionary *keys = [enabled isKindOfClass:[NSArray class]]
        ? MBStatusItemsMigratedKeys(@{@"GSMenuExtraEnabled": enabled}, _installed) : @{};
    for (NSString *key in keys) {
        NSString *name = [key substringFromIndex:[SBStatusItemVisibleKeyPrefix length]];
        NSStatusItem *shown = nil;
        for (NSStatusItem *item in SBStatusBarItems([NSStatusBar systemStatusBar])) {
            shown = [SBStatusItemSavedName(item) isEqualToString:name] ? item : shown;
        }
        if (shown != nil) {
            [shown setVisible:[keys[key] boolValue]];
        } else {
            [defaults setObject:keys[key] forKey:key];
        }
    }
    [defaults synchronize];
    [self loadNewBundles];
}

/* A Command-drag ended: the item moves to its new place, saved under the
   autosave names, or leaves the bar when dropped off it and its behavior
   allows that; otherwise it springs back to its place. */
- (void)dropped:(NSStatusItem *)item before:(NSStatusItem *)before after:(NSStatusItem *)after
            off:(BOOL)off
{
    if (off && SBStatusItemRemoveByUser(item)) {
        /* The pane still shows the old menu extras' list: it shows the
           item unticked, and ticking it brings the item back. */
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *domain = [[defaults persistentDomainForName:_oldSettingsDomain]
            mutableCopy] ?: [NSMutableDictionary dictionary];
        domain[@"GSMenuExtraEnabled"] = MBStatusItemsEnabledWithout(domain[@"GSMenuExtraEnabled"],
                                                                    _installed,
                                                                    SBStatusItemSavedName(item));
        [defaults setPersistentDomain:domain forName:_oldSettingsDomain];
        [defaults synchronize];
    } else if (!off) {
        NSArray *items = [self orderedItems];
        NSMutableArray *names = [NSMutableArray array];
        NSMutableDictionary *byName = [NSMutableDictionary dictionary];
        for (NSStatusItem *one in items) {
            [names addObject:SBStatusItemSavedName(one)];
            byName[SBStatusItemSavedName(one)] = one;
        }
        NSArray *order = MBStatusItemsMoved(names, SBStatusItemSavedName(item),
                                            SBStatusItemSavedName(before), SBStatusItemSavedName(after));
        for (NSUInteger i = 0; i < [order count]; i++) {
            SBStatusItemSavePosition(byName[order[i]], (NSInteger)i);
        }
    }
    [self layoutNow];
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

/* An item this session's list leaves out is hidden for the session, so
   its `visible` is NO and its refresh stops, while what is saved for it
   stays as it was. */
- (BOOL)shows:(NSStatusItem *)item
{
    SBStatusItemHideForSession(item, !MBStatusItemShownInSession(SBStatusItemSavedName(item),
                                                                 [self sessionList]));
    return [item isVisible] && SBStatusItemRequestedWidth(item) != 0.0;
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
        MBTellMenuDelegate(menu, YES);
        _poppedUp = menu;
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
    if (_poppedUp != nil && [notification object] == _poppedUp) {
        _poppedUp = nil;
        MBTellMenuDelegate([notification object], NO);
    }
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
