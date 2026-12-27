/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBBarController.h"
#import "MBBarWindow.h"
#import "MBBarMenuView.h"
#import "MBBarSplit.h"
#import "MBLifecycle.h"
#import "MenuBarCover.h"
#import "MenuBarGeometry.h"
#import "PrimaryMonitor.h"
#import <GNUstepGUI/GSTheme.h>
/* GSDisplayServer.h declares a few methods without a return type. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#include <X11/Xlib.h>
#include <X11/Xatom.h>

NSString *const MBScaleFactorDidChangeNotification =
    @"io.github.gershwin-desktop.ScaleFactorDidChange";

/* The slide-in at start: 0.3 s at about 60 frames a second (ARCHITECTURE
   "Timers"). */
static const NSTimeInterval MBSlideInDuration = 0.3;
static const NSTimeInterval MBSlideInFrame = 0.016;

/* How long a title stays highlighted after a key equivalent chose one of
   its items (ARCHITECTURE "Timers", Q227). */
static const NSTimeInterval MBTitleBlink = 0.15;

/* Room the old Menu leaves at the bar's right end, after its status items;
   the titles' view ends there, so it paints the same pixels. */
static const CGFloat MBBarEdgeMargin = 8.0;

@implementation MBBarController
{
    MBBarWindow *_window;
    MBBarView *_view;
    MenuBarGeometry _geometry;
    /* Top edge of the primary monitor, GNUstep screen coordinates. */
    CGFloat _screenTop;
    NSTimer *_slideTimer;
    NSTimeInterval _slideStart;
    MBBarMenuView *_menuView;
    NSView<MBBarTrailingView> *_trailingView;
    CGFloat _trailingWidth;
    /* Out of the way while another program's menu bar lies over this one. */
    MenuBarCover *_cover;
}

- (NSMenu *)shownMenu
{
    return [_menuView menu];
}

/* Where the titles end and the status items begin, on a whole device pixel
   (MBBarSplitX). */
- (CGFloat)splitX
{
    return MBBarSplitX(_geometry.contentSize.width, MBBarEdgeMargin, _trailingWidth,
                       [_window userSpaceScaleFactor]);
}

- (NSRect)menuViewFrame
{
    return NSMakeRect(0, 0, [self splitX], _geometry.contentSize.height);
}

- (NSView<MBBarTrailingView> *)trailingView
{
    return _trailingView;
}

- (void)setTrailingView:(NSView<MBBarTrailingView> *)view
{
    [_trailingView removeFromSuperview];
    _trailingView = view;
    if (view != nil) {
        [_view addSubview:view];
    }
    [self layoutTrailingView];
}

/* The trailing view ends at the same margin the titles' view ended at
   before (the old Menu's status items end there too), and chooses what it
   shows knowing how wide the titles are: they keep their room (Q072). */
- (void)layoutTrailingView
{
    if (_view == nil) {
        return;
    }
    NSMutableArray *titleWidths = [NSMutableArray array];
    NSInteger count = (NSInteger)[[[_menuView menu] itemArray] count];
    for (NSInteger i = 0; i < count; i++) {
        [titleWidths addObject:@(NSWidth([_menuView rectOfItemAtIndex:i]))];
    }
    CGFloat barWidth = _geometry.contentSize.width;
    _trailingWidth = _trailingView == nil ? 0.0
        : MAX(0.0, [_trailingView trailingWidthForBarWidth:barWidth titleWidths:titleWidths]);
    CGFloat split = [self splitX];
    [_trailingView setFrame:NSMakeRect(split, 0, barWidth - MBBarEdgeMargin - split,
                                       _geometry.contentSize.height)];
    [_menuView setFrame:[self menuViewFrame]];
    [_view setNeedsDisplay:YES];
}

- (void)patchMenus:(NSArray *)nodes
{
    MBPatchMenuStates([_menuView menu], nodes);
    [_menuView setNeedsDisplay:YES];
}

- (void)showMenus:(NSArray *)nodes title:(NSString *)title target:(id)target action:(SEL)action
{
    if (_view == nil) {
        return;
    }
    /* A fresh view each time: NSMenuView never forgets cells (Q013).  The
       old view's dropdown, if one is still up, goes with it (Q221). */
    if (_menuView != nil) {
        [self closeDropdown];
        [_menuView setMenu:nil];
        [_menuView removeFromSuperview];
        _menuView = nil;
    }
    NSMenu *menu = MBBarMenuFromNodes(title, nodes, target, action);
    MBBarMenuView *view = [[MBBarMenuView alloc] initWithFrame:[self menuViewFrame]];
    [view setHorizontal:YES];
    [view setMenu:menu];
    [view sizeToFit];
    [_view addSubview:view];
    _menuView = view;
    [self layoutTrailingView];
}

- (BOOL)menuIsOpen
{
    NSMenu *open = [[_menuView menu] attachedMenu];
    return open != nil && [[open window] isVisible];
}

- (void)closeDropdown
{
    /* By reference, through the view that opened it (Q220, Q221). */
    if ([self menuIsOpen]) {
        [_menuView detachSubmenu];
    }
    [_menuView setHighlightedItemIndex:-1];
}

- (void)blinkTitle:(NSString *)title
{
    /* An open menu or a highlighted title is the user's (Q227). */
    NSInteger index = [title length] > 0 ? [[_menuView menu] indexOfItemWithTitle:title] : -1;
    if (index < 0 || [self menuIsOpen] || [_menuView highlightedItemIndex] >= 0) {
        return;
    }
    [_menuView setHighlightedItemIndex:index];
    [_window display];
    /* The title blink of ARCHITECTURE.md section 7, in the modes the bar
       follows focus in. */
    [self performSelector:@selector(endBlink:) withObject:@(index) afterDelay:MBTitleBlink
                  inModes:@[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode,
                             NSModalPanelRunLoopMode ]];
}

- (void)endBlink:(NSNumber *)index
{
    if (![self menuIsOpen] && [_menuView highlightedItemIndex] == [index integerValue]) {
        [_menuView setHighlightedItemIndex:-1];
        [_window display];
    }
}

- (NSWindow *)window
{
    return _window;
}

- (NSView *)barView
{
    return _view;
}

/* libs-back's own connection: the bar's window lives on it, and the main
   thread owns it. */
static Display *MBBarDisplay(void)
{
    return (Display *)[GSCurrentServer() serverDevice];
}

static CGFloat MBGlobalScale(void)
{
    CGFloat factor = [[NSUserDefaults standardUserDefaults] floatForKey:@"GSScaleFactor"];
    return factor > 0.0 ? factor : 1.0;
}

/* Reads the primary monitor from the server, not from +[NSScreen screens],
   which lags a RandR change and whose index 0 is not always the primary
   (Q075).  The scale is the one the toolkit draws the primary at (Q076). */
- (void)readGeometry
{
    Display *dpy = MBBarDisplay();
    NSRect xRect;
    NSSize rootSize;
    if (!PrimaryMonitorQuery(dpy, &xRect, &rootSize)) {
        [NSException raise:NSInternalInconsistencyException
                    format:@"MenuNext: no X display to place the bar on"];
    }
    CGFloat global = MBGlobalScale();
    CGFloat scale = MenuBarScaleForMonitor(MenuBarMonitorDPI(dpy, xRect), global,
                                           MenuBarMonitorsHaveMixedScales(dpy, global));
    _geometry = MenuBarGeometryForMonitor(xRect, rootSize,
                                          [[GSTheme theme] menuBarHeight], scale);
    _screenTop = NSMaxY(PrimaryMonitorFlipRect(xRect, rootSize.height));
}

/* Dock type, sticky, out of taskbars and pagers, and the strut computed
   from the geometry, never from where the window is now (Q079, Q081).  Set
   before the window is mapped, so the window manager sees a dock from the
   start, and again whenever the geometry changes. */
- (void)applyWindowProperties
{
    Display *dpy = MBBarDisplay();
    GSDisplayServer *server = GSServerForWindow(_window);
    int number = (int)[_window windowNumber];
    if (dpy == NULL || server == nil || number <= 0) {
        return;
    }
    Window xid = (Window)(uintptr_t)[server windowDevice:number];
    if (xid == None) {
        return;
    }
    unsigned long *partial = _geometry.strut;
    XChangeProperty(dpy, xid, XInternAtom(dpy, "_NET_WM_STRUT", False), XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)partial, 4);
    XChangeProperty(dpy, xid, XInternAtom(dpy, "_NET_WM_STRUT_PARTIAL", False), XA_CARDINAL,
                    32, PropModeReplace, (unsigned char *)partial, 12);
    Atom states[3] = {XInternAtom(dpy, "_NET_WM_STATE_STICKY", False),
                      XInternAtom(dpy, "_NET_WM_STATE_SKIP_TASKBAR", False),
                      XInternAtom(dpy, "_NET_WM_STATE_SKIP_PAGER", False)};
    XChangeProperty(dpy, xid, XInternAtom(dpy, "_NET_WM_STATE", False), XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)states, 3);
    Atom dock = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DOCK", False);
    XChangeProperty(dpy, xid, XInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False), XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)&dock, 1);
    XFlush(dpy);
}

- (void)showBar
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    /* Observed before the first read, so no change can fall between
       reading the layout and listening for changes (Q089). */
    [nc addObserver:self selector:@selector(screenChanged:)
               name:NSApplicationDidChangeScreenParametersNotification object:nil];
    [[NSDistributedNotificationCenter defaultCenter]
        addObserver:self selector:@selector(scaleChanged:)
               name:MBScaleFactorDidChangeNotification object:nil];
    [self readGeometry];

    /* The size in points (the toolkit scales it), the origin in device
       pixels. */
    CGFloat height = [[GSTheme theme] menuBarHeight];
    NSRect rect = NSMakeRect(NSMinX(_geometry.windowFrame), NSMinY(_geometry.windowFrame),
                             _geometry.contentSize.width, height);
    _window = [[MBBarWindow alloc] initWithContentRect:rect
                                             styleMask:NSBorderlessWindowMask
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
    [_window setTitle:@"Menu"];
    [_window setBackgroundColor:[NSColor clearColor]];
    [_window setOpaque:NO];
    [_window setLevel:NSMainMenuWindowLevel + 1];
    [_window setCanHide:NO];
    [_window setHidesOnDeactivate:NO];
    [_window setReleasedWhenClosed:NO];
    _view = [[MBBarView alloc] initWithFrame:NSMakeRect(0, 0, _geometry.contentSize.width,
                                                        _geometry.contentSize.height)];
    [_window setContentView:_view];
    [self applyWindowProperties];

    /* One bar height above the screen; the slide-in brings it down. */
    [_window setFrameTopLeftPoint:NSMakePoint(NSMinX(_geometry.windowFrame),
                                              _screenTop + NSHeight(_geometry.windowFrame))];
    [_window orderFront:nil];
    /* The toolkit sets the window type from the level when it maps the
       window; the bar's own properties are put back. */
    [self applyWindowProperties];
    __unsafe_unretained MBBarController *controller = self;
    _cover = [[MenuBarCover alloc] initWithHandler:^(BOOL covered) {
        [controller setCovered:covered];
    }];

    /* A run loop timer, never the main dispatch queue, which does not
       drain before the run loop runs on FreeBSD (Q087). */
    _slideStart = [NSDate timeIntervalSinceReferenceDate];
    _slideTimer = [NSTimer timerWithTimeInterval:MBSlideInFrame target:self
                                        selector:@selector(slideStep:) userInfo:nil
                                         repeats:YES];
    /* A menu opened during the slide does not stop the bar half way
       (Q435). */
    for (NSString *mode in MBRunLoopModes()) {
        [[NSRunLoop currentRunLoop] addTimer:_slideTimer forMode:mode];
    }
}

- (void)setCovered:(BOOL)covered
{
    if (covered) {
        [self closeDropdown];
        [_window orderOut:nil];
    } else {
        /* The screen may have changed while the bar was away; layoutBar
           also puts the window properties back after mapping. */
        [_window orderFront:nil];
        [self layoutBar];
    }
}

- (void)slideStep:(NSTimer *)timer
{
    (void)timer;
    NSTimeInterval progress = ([NSDate timeIntervalSinceReferenceDate] - _slideStart)
                              / MBSlideInDuration;
    if (progress >= 1.0) {
        [_slideTimer invalidate];
        _slideTimer = nil;
        [self layoutBar];
        return;
    }
    /* Whole pixels only (Q088). */
    CGFloat top = MenuBarSlideInTop(_screenTop, NSHeight(_geometry.windowFrame), progress);
    [_window setFrameTopLeftPoint:NSMakePoint(NSMinX(_geometry.windowFrame), top)];
}

- (void)layoutBar
{
    if (_window == nil) {
        return;
    }
    [self readGeometry];
    if (_slideTimer != nil) {
        /* The slide-in ends with a layout from the server anyway. */
        return;
    }
    /* The toolkit switches a window to its screen's new factor on its own,
       before or after this, keeping the content size in points; a frame
       made from the points at the window's present factor ends right in
       both orders (a device frame was doubled when the switch came after). */
    CGFloat factor = [_window userSpaceScaleFactor];
    NSSize size = NSMakeSize(rint(_geometry.contentSize.width * factor),
                             rint(_geometry.contentSize.height * factor));
    NSRect frame = NSMakeRect(NSMinX(_geometry.windowFrame), _screenTop - size.height,
                              size.width, size.height);
    BOOL unchanged = NSEqualRects([_window frame], frame);
    [_window setFrame:frame display:NO];
    /* GNUstep frames count from the bottom of the X screen: when the
       primary moves down by as much as the screen grows, the frame stays
       equal and NSWindow skips it, so the window is placed directly (Q086). */
    if (unchanged && [_window windowNumber] > 0) {
        [GSServerForWindow(_window) placewindow:frame :(int)[_window windowNumber]];
    }
    [_view setFrame:NSMakeRect(0, 0, _geometry.contentSize.width,
                               _geometry.contentSize.height)];
    [_menuView setFrame:[self menuViewFrame]];
    [_menuView sizeToFit];
    [self layoutTrailingView];
    [self applyWindowProperties];
    [_view setNeedsDisplay:YES];
}

- (void)screenChanged:(NSNotification *)notification
{
    (void)notification;
    [self layoutBar];
}

- (void)scaleChanged:(NSNotification *)notification
{
    (void)notification;
    /* The defaults are cached per process; the pane wrote them in its own. */
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self layoutBar];
}

@end
