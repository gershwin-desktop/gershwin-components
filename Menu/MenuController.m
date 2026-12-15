/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "MenuController.h"
#import "MenuRunLoopModes.h"
#import "MenuBarView.h"
#import "AppMenuWidget.h"
#import "MenuProtocolManager.h"
#import "DBusMenuImporter.h"
#import "GTKMenuImporter.h"
#import "GNUStepMenuImporter.h"
#import "RoundedCornersView.h"
#import "X11ShortcutManager.h"
#import "ActionSearch.h"
#import "MenuUtils.h"
#import "MenuExtraManager.h"
#import "MenuBarLayout.h"
#import "MenuBarGeometry.h"
#import "PrimaryMonitor.h"
#import "MenuWindowWatchdog.h"
#import "WindowMonitor.h"
#import "MenuProfiler.h"
#import "SystemActions.h"
#import "EnergyPMSet.h"
#import "EnergyDisplaySleepFollower.h"
#import "ForceQuitPanel.h"
#import "MediaKeyController.h"
#import "MediaHub.h"
#import "MenuTrackingKeyboard.h"

#import "GNUstepGUI/GSTheme.h"
/* GSDisplayServer.h declares a few methods without a return type, which
   this build warns about; the header is gnustep-gui's, not ours. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#import <X11/Xlib.h>
#import <X11/XF86keysym.h>
#import <X11/Xatom.h>
#import <X11/Xutil.h>
#import <sys/select.h>
#if MENU_PROFILING
#import <sys/resource.h>
#endif
#import <errno.h>
#import <unistd.h>
#import <poll.h>
#import <fcntl.h>
#ifdef __linux__
#import <linux/input.h>
#endif
#import <dispatch/dispatch.h>

@interface TimeMenuView : NSMenuView
@end

@implementation TimeMenuView

- (void)drawRect:(NSRect)dirtyRect
{
    // Clear with transparent background to let the MenuBarView background show through
    [[NSColor clearColor] set];
    NSRectFill(dirtyRect);
    
    // Draw menu items with transparent background
    [super drawRect:dirtyRect];
}

- (BOOL)isOpaque
{
    return NO;
}

@end

/* The menu bar window.  The controller places it on the primary monitor
 * from the X server's state whenever the screens change
 * (screenParametersChanged:), so the toolkit's own reaction, moving every
 * window by as much as its monitor moved, is left out: on top of the
 * controller's placement it moved the bar a second time, by the primary's
 * offset, often onto a monitor with another scale, which then resized it
 * (2400x35 instead of 1920x28 after the primary moved below a 100%
 * monitor). */
@interface MenuBarWindow : NSWindow
@property (nonatomic, weak) AppMenuWidget *pressListener;
@end

@implementation MenuBarWindow

/* Every press anywhere in the bar, including empty space and menu extras,
 * which start no menu tracking, is a click outside the current app.
 *
 * A press that opens a menu returns only when the menu closes: GNUstep
 * tracks the menu inside it.  The keyboard is Menu's for that long, so
 * that Escape, the arrow keys and Return work in the menu (the theme's
 * tracking handles them once they are in the queue) and no key reaches the
 * application behind it, which keeps the focus all along. */
- (void)sendEvent:(NSEvent *)event
{
    NSEventType type = [event type];
    if (type != NSLeftMouseDown && type != NSRightMouseDown && type != NSOtherMouseDown) {
        [super sendEvent:event];
        return;
    }
    [self.pressListener noteMenuBarPressed];
    /* A press may open the system menu: what the user put into the Menu
       Items folder since is read now, before the menu is tracked. */
    if (type == NSLeftMouseDown) {
        [self.pressListener refreshMenuItemsFolder];
    }
    /* A press on the screen's top row arrives just above the bar's
       views; it is moved into them, so the menus open at the edge. */
    NSPoint location = [event locationInWindow];
    NSPoint inside = MenuBarPointOffTopEdge(location, NSHeight([self frame]));
    if (!NSEqualPoints(inside, location)) {
        event = [NSEvent mouseEventWithType:type
                                   location:inside
                              modifierFlags:[event modifierFlags]
                                  timestamp:[event timestamp]
                               windowNumber:[event windowNumber]
                                    context:[event context]
                                eventNumber:[event eventNumber]
                                 clickCount:[event clickCount]
                                   pressure:[event pressure]];
    }

    MenuTrackingKeyboard *keyboard = [MenuTrackingKeyboard sharedKeyboard];
    [keyboard beginTracking];
    @try {
        [super sendEvent:event];
    } @finally {
        [keyboard endTracking];
    }
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification
{
}

@end

@interface MenuController () <MenuExtraManagerDelegate>
{
    MediaKeyController *_mediaKeyController;
    MediaHub *_mediaHub;
    NSThread *_powerKeyThread;
    volatile BOOL _powerKeyMonitorRunning;
    int _powerKeyFDs[16];
    int _powerKeyFDCount;
    NSTimeInterval _lastMenuAtomsReassertTime;
    MenuWatchdogState _watchdogState;
    /* Window frame, content size and strut of the bar on the primary
     * monitor; refreshed together with screenFrame. */
    MenuBarGeometry _barGeometry;
}
@end

@implementation MenuController

static CGFloat MenuControllerLastScaleFactor = 1.0;
/* The primary monitor's scale the bar was last laid out for; 0 before the
 * first layout. */
static CGFloat MenuControllerBarScale = 0;

/* Current GSScaleFactor (1.0 when unset or non-positive). */
static CGFloat MenuControllerScaleFactor(void)
{
  CGFloat factor = [[NSUserDefaults standardUserDefaults] floatForKey:@"GSScaleFactor"];
  return (factor > 0.0) ? factor : 1.0;
}

/* The bar's geometry on the primary monitor, read from the X server rather
 * than +[NSScreen screens]: right after a RandR change the screen list can
 * still describe the old layout, and its index 0 is the primary only while
 * a RandR primary is set.  primaryFrame receives the primary monitor's
 * frame in GNUstep screen coordinates (device pixels). */
static MenuBarGeometry MenuControllerBarGeometry(NSRect *primaryFrame)
{
  NSRect xRect;
  NSSize rootSize;

  if (!PrimaryMonitorQuery([MenuUtils sharedDisplay], &xRect, &rootSize))
    {
      [NSException raise:NSInternalInconsistencyException
                  format:@"MenuController: no X display to place the menu bar on"];
    }
  *primaryFrame = PrimaryMonitorFlipRect(xRect, rootSize.height);
  /* With per-monitor scales the toolkit draws the bar at the primary's own
   * factor, which differs from GSScaleFactor when the primary is not the
   * monitor GSScaleFactor was chosen for; laid out at GSScaleFactor the
   * extras ended short of the bar's right edge.  Without mixed scales the
   * toolkit uses GSScaleFactor and ignores the output's DPI, and so must we,
   * or the bar is laid out for one scale and drawn at another. */
  MenuControllerBarScale = MenuBarScaleForMonitor(
      MenuBarMonitorDPI([MenuUtils sharedDisplay], xRect),
      MenuControllerScaleFactor(),
      MenuBarMonitorsHaveMixedScales([MenuUtils sharedDisplay],
                                     MenuControllerScaleFactor()));
  return MenuBarGeometryForMonitor(xRect, rootSize,
                                   [[GSTheme theme] menuBarHeight],
                                   MenuControllerBarScale);
}

/* Menu bar height in device pixels: the bar keeps the primary monitor's
 * width but its height grows/shrinks with the primary's scale. */
static CGFloat MenuControllerMenuBarHeight(void)
{
  CGFloat scale = (MenuControllerBarScale > 0) ? MenuControllerBarScale
                                               : MenuControllerScaleFactor();
  return [[GSTheme theme] menuBarHeight] * scale;
}

#if MENU_PROFILING
static NSTimeInterval MenuControllerTimevalToSeconds(struct timeval value)
{
    return (NSTimeInterval)value.tv_sec + ((NSTimeInterval)value.tv_usec / 1000000.0);
}
#endif

// Minimum delay (seconds) between DBus fd re-arms.
// Prevents CPU tight-loop when GNUstep NSFileHandle fires
// continuously because the DBus socket is always readable
// (libdbus internal buffering keeps select() returning "ready").
#define DBUS_REARM_DELAY 0.1

// Maximum throttle delay (seconds) when DBus fd fires but no messages arrive
#define DBUS_MAX_THROTTLE_DELAY 2.0

- (void)dbusFileDescriptorReady:(NSNotification *)notification {
    MENU_PROFILE_BEGIN(dbusFileDescriptorReady);

    // Always handle DBus traffic on the main thread to avoid races with UI work
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self dbusFileDescriptorReady:notification];
        });
        MENU_PROFILE_END(dbusFileDescriptorReady);
        return;
    }

    // Throttle if DBus fd keeps firing with no messages
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now < self.dbusThrottleUntil) {
        // Skip processing but still schedule re-arm after throttle delay
        [NSObject cancelPreviousPerformRequestsWithTarget:self
                                                 selector:@selector(rearmDBusSource)
                                                   object:nil];
        [self performSelector:@selector(rearmDBusSource)
                   withObject:nil
                   afterDelay:(self.dbusThrottleUntil - now)];
        MENU_PROFILE_END(dbusFileDescriptorReady);
        return;
    }

    NSDebugLog(@"MenuController: DBus file descriptor reported data available");

    // Lock the menu window from redrawing during DBus processing to prevent flashing
    [self.menuBar disableFlushWindow];

    NSUInteger messageCountBefore = [[MenuProtocolManager sharedManager] pendingMessageCount];
    @try {
        [[MenuProtocolManager sharedManager] processDBusMessages];
    }
    @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"MenuController: Exception processing DBus messages: %@", exception);
    }

    // Re-enable window drawing and flush all pending updates at once
    [self.menuBar enableFlushWindow];
    [self.menuBar flushWindow];

    NSUInteger messageCountAfter = [[MenuProtocolManager sharedManager] pendingMessageCount];
    /* Messages waiting before the dispatch were handled by it, so the count
       usually drops to zero: that is traffic, not an empty wakeup, and must
       not make the next calls wait for the back-off. */
    BOOL gotMessages = (messageCountBefore > 0 || messageCountAfter > 0);

    // If fd fired but we got no messages, implement exponential backoff
    if (!gotMessages) {
        self.dbusEmptyProcessingCount++;
        if (self.dbusEmptyProcessingCount > 3) {
            /* Cap the shift: dbusEmptyProcessingCount grows without bound while
             * the fd stays hot-with-no-data, and (1 << 63+) on an NSUInteger
             * is undefined and would wrap the delay to garbage, defeating the
             * throttle entirely.  1<<8 * 0.1s = 25.6s, already far above the
             * DBUS_MAX_THROTTLE_DELAY cap. */
            NSUInteger shift = self.dbusEmptyProcessingCount - 3;
            if (shift > 8) shift = 8;
            // Exponential backoff: 0.1 -> 0.2 -> 0.4 -> 0.8 -> 1.6 -> 2.0 (capped)
            NSTimeInterval backoffDelay = MIN(DBUS_REARM_DELAY * (double)(1UL << shift), DBUS_MAX_THROTTLE_DELAY);
            self.dbusThrottleUntil = now + backoffDelay;
            NSDebugLLog(@"gwcomp", @"MenuController: DBus throttle backing off to %.1fs (empty count=%lu)",
                        backoffDelay, (unsigned long)self.dbusEmptyProcessingCount);
        }
    } else {
        // Got messages - reset throttle state
        if (self.dbusEmptyProcessingCount > 0) {
            NSDebugLLog(@"gwcomp", @"MenuController: DBus throttle reset (was %lu empty cycles)",
                        (unsigned long)self.dbusEmptyProcessingCount);
        }
        self.dbusEmptyProcessingCount = 0;
        self.dbusThrottleUntil = 0;
    }

    // Delay re-arm to prevent CPU tight-loop.  The DBus fd is almost always
    // "ready to read" on GNUstep (libdbus buffers internally), so immediate
    // re-arm would fire again on the very next run-loop iteration, spinning
    // the CPU indefinitely.  A short delay breaks the cycle while keeping
    // DBus message latency under 150 ms - more than adequate for menu updates.
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(rearmDBusSource)
                                               object:nil];
    NSTimeInterval rearmDelay = gotMessages ? DBUS_REARM_DELAY : MAX(DBUS_REARM_DELAY, self.dbusThrottleUntil - now);
    [self performSelector:@selector(rearmDBusSource)
               withObject:nil
               afterDelay:rearmDelay];

    MENU_PROFILE_END(dbusFileDescriptorReady);
}

- (void)rearmDBusSource
{
    if (self.dbusFileHandle) {
        @try {
            [self.dbusFileHandle waitForDataInBackgroundAndNotify];
        }
        @catch (NSException *exception) {
            NSDebugLLog(@"gwcomp", @"MenuController: Exception re-arming DBus file handle: %@", exception);
            self.dbusFileHandle = nil;
        }
    }
}

- (void)pollDBusMessages:(NSTimer *)timer
{
    MENU_PROFILE_BEGIN(pollDBusMessages);

    // Always handle DBus traffic on the main thread
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pollDBusMessages:timer];
        });
        MENU_PROFILE_END(pollDBusMessages);
        return;
    }
    
    // Process any pending D-Bus messages
    @try {
        [[MenuProtocolManager sharedManager] processDBusMessages];
    }
    @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"MenuController: Exception polling DBus messages: %@", exception);
    }

    MENU_PROFILE_END(pollDBusMessages);
}

- (id)init
{
    NSDebugLLog(@"gwcomp", @"MenuController: Initializing controller...");
    self = [super init];
    if (self) {
        // Initialize trailing-edge debounce properties to prevent infinite loops
        self.lastActiveWindowScanTime = 0;
        
        // Initialize window monitor
        self.windowMonitor = [WindowMonitor sharedMonitor];
        
        NSDebugLLog(@"gwcomp", @"MenuController: Controller initialized successfully. Active window: 0x%lx", (unsigned long)[self.windowMonitor currentActiveWindow]);
    }
    return self;
}

- (NSColor *)backgroundColor
{
    NSColor *color = [[GSTheme theme] menuItemBackgroundColor];
    return color;
}

- (NSColor *)transparentColor
{
    NSColor *color = [NSColor colorWithCalibratedRed:0.992 green:0.992 blue:0.992 alpha:0.0];
    return color;
}

- (NSArray *)menuBarX11Windows
{
    Display *display = [MenuUtils sharedDisplay];
    if (!display) {
        return @[];
    }

    pid_t pid = getpid();
    NSString *menuBarTitle = [self.menuBar title];
    NSArray *windows = [MenuUtils getAllWindows];
    NSMutableArray *candidates = [NSMutableArray array];
    const CGFloat menuBarHeight = MenuControllerMenuBarHeight();

    // Discover directly from root children first. This catches windows even when
    // they are temporarily absent from _NET_CLIENT_LIST.
    Window root = DefaultRootWindow(display);
    Window rootRet = None;
    Window parentRet = None;
    Window *children = NULL;
    unsigned int nchildren = 0;
    if (XQueryTree(display, root, &rootRet, &parentRet, &children, &nchildren) != 0 && children) {
        unsigned int i;
        for (i = 0; i < nchildren; i++) {
            Window w = children[i];
            XWindowAttributes attrs;
            if (XGetWindowAttributes(display, w, &attrs) == 0 || attrs.map_state == IsUnmapped) {
                continue;
            }
            /* Transient override-redirect windows (dropdown menus, popups,
               tooltips) are never the menu bar; skip before querying them. */
            if (attrs.override_redirect) {
                continue;
            }

            NSString *name = [MenuUtils getWindowProperty:(unsigned long)w atomName:@"_NET_WM_NAME"];
            if (!name || [name length] == 0) {
                name = [MenuUtils getWindowProperty:(unsigned long)w atomName:@"WM_NAME"];
            }
            if (!(menuBarTitle && [menuBarTitle length] > 0 && [name isEqualToString:menuBarTitle])) {
                continue;
            }

            // Prefer top-strip windows with bar-like geometry.
            // menuBarHeight already accounts for GSScaleFactor.
            {
                if ((CGFloat)attrs.height > (menuBarHeight * 2.0) || attrs.width < 100) {
                    continue;
                }
            }

            NSNumber *candidate = [NSNumber numberWithUnsignedLong:(unsigned long)w];
            if (![candidates containsObject:candidate]) {
                [candidates addObject:candidate];
            }
        }
        XFree(children);
    }

    // Additional strategy: managed top-level clients titled like our menu bar.
    // Some WMs/backends do not expose _NET_WM_PID for this window.
    for (NSNumber *windowNum in windows) {
        unsigned long xid = [windowNum unsignedLongValue];
        NSString *name = [MenuUtils getWindowProperty:xid atomName:@"_NET_WM_NAME"];
        if (!name || [name length] == 0) {
            name = [MenuUtils getWindowProperty:xid atomName:@"WM_NAME"];
        }

        if (menuBarTitle && [menuBarTitle length] > 0 && [name isEqualToString:menuBarTitle]) {
            XWindowAttributes attrs;
            if (XGetWindowAttributes(display, (Window)xid, &attrs) != 0 && attrs.map_state != IsUnmapped) {
                [candidates addObject:[NSNumber numberWithUnsignedLong:xid]];
            }
        }
    }

    // Secondary strategy: include mapped dock-like windows from this process.
    Atom windowTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", False);
    Atom dockAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", False);
    for (NSNumber *windowNum in windows) {
        unsigned long xid = [windowNum unsignedLongValue];
        if ((pid_t)[MenuUtils getWindowPID:xid] != pid) {
            continue;
        }

        Atom actualType;
        int actualFormat;
        unsigned long nitems = 0;
        unsigned long bytesAfter = 0;
        unsigned char *prop = NULL;
        BOOL isDockType = NO;
        if (XGetWindowProperty(display, (Window)xid, windowTypeAtom, 0, 8, False, XA_ATOM,
                               &actualType, &actualFormat, &nitems, &bytesAfter, &prop) == Success && prop) {
            Atom *atoms = (Atom *)prop;
            unsigned long i;
            for (i = 0; i < nitems; i++) {
                if (atoms[i] == dockAtom) {
                    isDockType = YES;
                    break;
                }
            }
            XFree(prop);
        }

        if (isDockType) {
            XWindowAttributes attrs;
            if (XGetWindowAttributes(display, (Window)xid, &attrs) != 0 && attrs.map_state != IsUnmapped) {
                NSNumber *candidate = [NSNumber numberWithUnsignedLong:xid];
                if (![candidates containsObject:candidate]) {
                    [candidates addObject:candidate];
                }
            }
        }
    }

    // Fallback: include any visible top-level window from this process.
    for (NSNumber *windowNum in windows) {
        unsigned long xid = [windowNum unsignedLongValue];
        if ((pid_t)[MenuUtils getWindowPID:xid] != pid) {
            continue;
        }
        XWindowAttributes attrs;
        if (XGetWindowAttributes(display, (Window)xid, &attrs) != 0 && attrs.map_state != IsUnmapped) {
            NSNumber *candidate = [NSNumber numberWithUnsignedLong:xid];
            if (![candidates containsObject:candidate]) {
                [candidates addObject:candidate];
            }
        }
    }

    return candidates;
}

/* Resolve the menu bar's X11 window ID directly from the GNUstep display
   server.  This is far more reliable than searching root children by
   title/geometry, which can fail when GSScaleFactor causes the X11 window
   height to exceed heuristic filters.  Returns 0 when the bar does not exist
   or is not yet mapped. */
- (Window)menuBarX11Window
{
    if (!self.menuBar) {
        NSDebugLLog(@"gwcomp", @"MenuController: No menuBar window to resolve X11 window for");
        return (Window)0;
    }

    GSDisplayServer *srv = GSServerForWindow(self.menuBar);
    if (!srv)
        srv = GSCurrentServer();
    if (!srv) {
        NSDebugLLog(@"gwcomp", @"MenuController: No GSDisplayServer available for strut setup");
        return (Window)0;
    }

    int winNum = [self.menuBar windowNumber];
    if (winNum <= 0) {
        NSDebugLLog(@"gwcomp", @"MenuController: menuBar windowNumber is %d, not mapped yet", winNum);
        return (Window)0;
    }

    Window menuBarWindow = (Window)(uintptr_t)[srv windowDevice: winNum];
    if (menuBarWindow == (Window)0) {
        NSDebugLLog(@"gwcomp", @"MenuController: Could not resolve X11 window from windowNumber %d", winNum);
        return (Window)0;
    }
    return menuBarWindow;
}

/* Clear the EWMH strut properties so the window manager releases the screen
   area the menu bar reserved.  This must be done BEFORE the bar is moved or
   resized on a screen geometry or scale-factor change; the struts are only
   re-applied (applyMenuBarDockAndStrutProperties) once the bar has been
   repositioned and resized, so the WM never keeps stale reserved space. */
- (void)removeMenuBarStruts
{
    Display *display = [MenuUtils sharedDisplay];
    if (!display) {
        NSDebugLLog(@"gwcomp", @"MenuController: Cannot open X11 display to clear menu bar struts");
        return;
    }

    Window menuBarWindow = [self menuBarX11Window];
    if (menuBarWindow == (Window)0) {
        NSDebugLLog(@"gwcomp", @"MenuController: No menu bar X11 window to clear struts");
        return;
    }

    unsigned long zero[4] = {0, 0, 0, 0};
    unsigned long zeroPartial[12] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    XChangeProperty(display, menuBarWindow,
                    XInternAtom(display, "_NET_WM_STRUT", False),
                    XA_CARDINAL, 32, PropModeReplace,
                    (unsigned char *)zero, 4);
    XChangeProperty(display, menuBarWindow,
                    XInternAtom(display, "_NET_WM_STRUT_PARTIAL", False),
                    XA_CARDINAL, 32, PropModeReplace,
                    (unsigned char *)zeroPartial, 12);
    XSync(display, False);

    NSDebugLLog(@"gwcomp", @"MenuController: Cleared menu bar struts on XID 0x%lx",
                (unsigned long)menuBarWindow);
}

- (void)applyMenuBarDockAndStrutProperties
{
    Display *display = [MenuUtils sharedDisplay];
    if (!display) {
        NSDebugLLog(@"gwcomp", @"MenuController: Cannot open X11 display to apply menu bar struts");
        return;
    }

    Window menuBarWindow = [self menuBarX11Window];
    if (menuBarWindow == (Window)0) {
        NSDebugLLog(@"gwcomp", @"MenuController: No menu bar X11 window for strut setup");
        return;
    }

    XWindowAttributes attrs;
    if (XGetWindowAttributes(display, menuBarWindow, &attrs) == 0 || attrs.map_state == IsUnmapped) {
        NSDebugLLog(@"gwcomp", @"MenuController: Menu bar X11 window 0x%lx not yet mapped",
                    (unsigned long)menuBarWindow);
        return;
    }

    /* The strut must reserve the strip where the bar is SUPPOSED to be - the
     * top of the primary monitor - not where the window currently happens to
     * be.  Right after a resolution change the GNUstep backend can still
     * convert coordinates using the previous screen height, briefly placing
     * the bar at a wrong Y; deriving the strut from that transient position
     * (as XTranslateCoordinates would) leaves a stale, oversized strut.  Its
     * x range stays on the primary, so other monitors keep their top strip. */
    unsigned long strutPartial[12];
    memcpy(strutPartial, _barGeometry.strut, sizeof(strutPartial));
    unsigned long strut[4] = {strutPartial[0], strutPartial[1],
                              strutPartial[2], strutPartial[3]};

    Atom strutAtom = XInternAtom(display, "_NET_WM_STRUT", False);
    Atom strutPartialAtom = XInternAtom(display, "_NET_WM_STRUT_PARTIAL", False);
    XChangeProperty(display, menuBarWindow, strutAtom, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)strut, 4);
    XChangeProperty(display, menuBarWindow, strutPartialAtom, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)strutPartial, 12);

    Atom stateAtom = XInternAtom(display, "_NET_WM_STATE", False);
    Atom stickyAtom = XInternAtom(display, "_NET_WM_STATE_STICKY", False);
    Atom skipTaskbarAtom = XInternAtom(display, "_NET_WM_STATE_SKIP_TASKBAR", False);
    Atom skipPagerAtom = XInternAtom(display, "_NET_WM_STATE_SKIP_PAGER", False);
    Atom stateAtoms[3] = {stickyAtom, skipTaskbarAtom, skipPagerAtom};
    XChangeProperty(display, menuBarWindow, stateAtom, XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)stateAtoms, 3);

    // Explicitly set _NET_WM_WINDOW_TYPE_DOCK so the WM treats this
    // window as a panel/dock (reserves space, keeps above, etc.).
    Atom wmTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", False);
    Atom dockAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", False);
    XChangeProperty(display, menuBarWindow, wmTypeAtom, XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)&dockAtom, 1);

    XSync(display, False);

    NSLog(@"MenuController: Applied strut properties to XID 0x%lx "
          @"(size=%dx%d top=%lu x-range=%lu..%lu)",
          (unsigned long)menuBarWindow, attrs.width, attrs.height,
          strutPartial[2], strutPartial[8], strutPartial[9]);
}

- (void)extrasEnabledSetDidChange:(NSNotification *)notification
{
    /* The set of enabled extras changed (a preferences toggle, or a
       reload) - their total width did too, so the title/extras split may
       need to change with it. */
    [self recomputeMenuBarLayout];
}

- (void)appMenuWidgetDidRebuildMenu:(NSNotification *)notification
{
    /* The active window/application switched, so the app's own menu
       titles changed too - re-run the same decision. */
    [self recomputeMenuBarLayout];
}

- (void)menuExtraManagerNeedsLayout:(MenuExtraManager *)manager
{
    /* An extra appeared or went away, so the space the extras take changed
       and the app titles have to be laid out against what is left of the
       bar.  This is the same decision as for a preferences toggle, reached
       because a single extra's own content came or went. */
    [self recomputeMenuBarLayout];
}

/* Decide, and apply, how many of the active application's own menu titles
 * and how many menu extras the bar can show directly at its current width -
 * the app's own titles keep priority; see +[MenuBarLayout
 * layoutForBarWidth:...] for the rule.  Called whenever either side of that
 * decision can have changed: the bar was resized (screenParametersChanged),
 * the enabled extras changed (extrasEnabledSetDidChange:), or the active
 * window's menu was rebuilt (appMenuWidgetDidRebuildMenu:). */
- (void)recomputeMenuBarLayout
{
    if (!self.appMenuWidget || !self.menuExtraManager || !self.menuBarView) return;

    /* A chevron standing in for whatever gets folded away is sized like an
       ordinary short title/extra rather than measured itself, to avoid a
       chicken-and-egg dependency on the very layout being decided. */
    const CGFloat kOverflowItemWidth = 28.0;

    CGFloat barWidth = NSWidth([self.menuBarView bounds]);
    NSArray<NSNumber *> *titleWidths = [self.appMenuWidget topLevelItemWidths];
    NSArray<NSNumber *> *extraWidths = [self.menuExtraManager naturalExtraWidthsLeastImportantFirst];

    NSRect oldWidgetFrame = [self.appMenuWidget frame];
    CGFloat oldExtrasWidth = [self.menuExtraManager extrasMenuWidth];

    NSUInteger visibleTitleCount = [titleWidths count];
    NSUInteger collapsedExtraCount = 0;
    [MenuBarLayout layoutForBarWidth:barWidth
                            edgeMargin:GSExtrasEdgeMargin
                           titleWidths:titleWidths
                    titleOverflowWidth:kOverflowItemWidth
                           extraWidths:extraWidths
                    extraOverflowWidth:kOverflowItemWidth
                     visibleTitleCount:&visibleTitleCount
                   collapsedExtraCount:&collapsedExtraCount];

    [self.appMenuWidget setVisibleTopLevelItemCount:visibleTitleCount];
    [self.menuExtraManager setCollapsedExtraCount:collapsedExtraCount];

    CGFloat extrasWidth = [self.menuExtraManager extrasMenuWidth];
    NSView *extrasMenuView = nil;
    for (NSView *subview in [self.menuBarView subviews]) {
        if ([subview isKindOfClass:[NSMenuView class]]) {
            extrasMenuView = subview;
            break;
        }
    }
    CGFloat barHeight = NSHeight([self.menuBarView bounds]);
    if (extrasMenuView) {
        /* Not a plain setFrame: the group keeps its right edge pinned for its
         * own later resizes, and that pin still has the old bar width after a
         * scale factor change, which left the extras off the right edge. */
        [self.menuExtraManager placeExtrasViewWithWidth:extrasWidth];
    }

    CGFloat widgetWidth = barWidth - extrasWidth - GSExtrasEdgeMargin;
    NSRect widgetFrame = NSMakeRect(0, 0, widgetWidth, barHeight);
    [self.appMenuWidget setFrame:widgetFrame];
    /* A window switch mostly changes only the titles: redraw the whole
       bar, extras and clock too, only when the layout moved something. */
    if (NSEqualRects(oldWidgetFrame, widgetFrame) && oldExtrasWidth == extrasWidth) {
        [self.menuBarView setNeedsDisplayInRect:widgetFrame];
    } else {
        [self.menuBarView setNeedsDisplay:YES];
    }
}

/* A dropdown menu keeps its window between uses, with the device size it had
 * when it was last laid out (user size * GSScaleFactor then).  After a scale
 * factor change the cells are drawn at the new scale but the window is still
 * the old size, so the Applications and System Preferences menus came up cut
 * off or with empty space. */
- (void)refreshSizesOfMenu:(NSMenu *)menu visited:(NSMutableSet *)visited
{
    if (menu == nil) return;
    NSValue *key = [NSValue valueWithNonretainedObject:menu];
    if ([visited containsObject:key]) return;
    [visited addObject:key];

    NSMenuView *representation = [menu menuRepresentation];
    if (representation && ![representation isHorizontal]) {
        [representation sizeToFit];
        NSWindow *window = [menu window];
        if (window && ![window isVisible]) {
            [window setContentSize:[representation frame].size];
            /* The backend turns the frame into device pixels when it is set;
             * an equal frame is not set again, so the window would stay at
             * the size of the old scale. */
            [window setFrame:[window frame] display:NO];
        }
    }

    for (NSMenuItem *item in [menu itemArray]) {
        [self refreshSizesOfMenu:[item submenu] visited:visited];
    }
}

- (void)refreshDropdownSizes
{
    NSMutableSet *visited = [NSMutableSet set];
    AppMenuWidget *widget = self.appMenuWidget;

    [self refreshSizesOfMenu:widget.currentMenu visited:visited];
    [self refreshSizesOfMenu:widget.systemMenu visited:visited];
    [self refreshSizesOfMenu:widget.cachedSystemMenu visited:visited];
    [self refreshSizesOfMenu:widget.cachedAppsSubmenu visited:visited];
    [self refreshSizesOfMenu:widget.systemPrefsSubmenu visited:visited];
    [[ActionSearchController sharedController] scaleFactorDidChange];
}

- (void)checkScaleFactor:(NSTimer *)timer
{
    // GNUstep caches defaults per-process; synchronize re-reads the store so
    // external writes (defaults tool, Display prefPane) become visible.
    [[NSUserDefaults standardUserDefaults] synchronize];

    CGFloat factor = [[NSUserDefaults standardUserDefaults] floatForKey:@"GSScaleFactor"];
    if (factor == 0.0)
        factor = 1.0;

    if (factor == MenuControllerLastScaleFactor)
        return;

    NSDebugLLog(@"gwcomp", @"MenuController: GSScaleFactor changed from %.3f to %.3f", MenuControllerLastScaleFactor, factor);
    MenuControllerLastScaleFactor = factor;
    [self screenParametersChanged: nil];
}

- (void)screenParametersChanged:(NSNotification *)notification
{
    NSDebugLLog(@"gwcomp", @"MenuController: Screen parameters changed, repositioning menu bar");

    if (!self.menuBar) {
        NSDebugLLog(@"gwcomp", @"MenuController: Menu bar not yet created, skipping reposition");
        return;
    }

    /* First release the screen area the old struts reserved, so the window
     * manager does not keep stale space while we move and resize the bar
     * below.  The struts are re-applied at the end once the bar is in place. */
    [self removeMenuBarStruts];

    // The primary monitor may have changed, moved or been resized: the bar
    // follows it, global menu and extras together.
    [self refreshScreenGeometry];

    /* Content views live in the window's user coordinate space, which GNUstep
     * scales by GSScaleFactor when rendering (device = user * sf).  Size them
     * in that space so they render to the device window size; the window frame
     * itself is set to the device size below. */
    CGFloat contentW = _barGeometry.contentSize.width;
    CGFloat contentH = _barGeometry.contentSize.height;

    // Reposition and resize the menu bar window using the screen frame origin
    // (the origin may be non-zero if the virtual desktop geometry changed)
    [self positionMenuBarWindow];

    // Resize the background view
    [self.menuBarView setFrame:NSMakeRect(0, 0, contentW, contentH)];

    // Re-run the title/extras layout decision for the new width, and
    // reposition the extras view and the app menu widget accordingly - the
    // app's own titles keep priority; extras collapse first when the bar
    // is too narrow for both (see +[MenuBarLayout layoutForBarWidth:...]).
    [self recomputeMenuBarLayout];

    // Re-layout the menu items so they reflow to the new bar width/height
    // (fonts/images scale with GSScaleFactor, changing item widths) even
    // when the fold decision above did not itself change.
    [self.appMenuWidget.menuView sizeToFit];
    [self.appMenuWidget setNeedsDisplay:YES];

    // Resize rounded corners view
    CGFloat cornerHeight = 10.0;
    [self.roundedCornersView setFrame:NSMakeRect(0, contentH - cornerHeight,
                                                  contentW, cornerHeight)];

    // Update the MenuExtraManager's cached bar width
    [self.menuExtraManager setScreenWidth:contentW];

    // The dropdowns that were opened before keep the window size of the old
    // scale factor; they are measured again.
    [self refreshDropdownSizes];

    // Keep EWMH dock/strut properties synchronized with current geometry.
    [self applyMenuBarDockAndStrutProperties];

    // Redraw
    [self.menuBar display];
    NSDebugLLog(@"gwcomp", @"MenuController: Menu bar repositioned successfully");

    /* The GNUstep backend may still convert GNUstep -> X11 coordinates with
     * the previous screen height right after a resolution change, misplacing
     * the bar.  Re-apply the position once the backend has settled. */
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(repositionMenuBarAfterScreenChange)
                                               object:nil];
    [self performSelector:@selector(repositionMenuBarAfterScreenChange)
               withObject:nil
               afterDelay:0.5];
}

- (void)refreshScreenGeometry
{
    NSRect primary;

    _barGeometry = MenuControllerBarGeometry(&primary);
    self.screenFrame = primary;
    self.screenSize = primary.size;
    NSDebugLLog(@"gwcomp", @"MenuController: Primary monitor %.0f,%.0f %.0fx%.0f (scale=%.2f)",
                primary.origin.x, primary.origin.y,
                primary.size.width, primary.size.height, MenuControllerBarScale);
}

- (void)positionMenuBarWindow
{
    NSRect menuRect = _barGeometry.windowFrame;
    BOOL unchanged = NSEqualRects([self.menuBar frame], menuRect);
    [self.menuBar setFrame:menuRect display:NO];
    [self.menuBar setFrameTopLeftPoint:NSMakePoint(NSMinX(menuRect), NSMaxY(menuRect))];
    /* GNUstep frames count from the bottom of the X screen: when the
     * primary moves down by as much as the screen grows (another monitor
     * put above it), the bar's frame stays the same and NSWindow skips an
     * equal frame, so the window has to be placed again for the new screen
     * height.  MenuBarWindow leaves this to us. */
    if (unchanged && [self.menuBar windowNumber] > 0) {
        [GSServerForWindow(self.menuBar) placewindow:menuRect
                                                    :(int)[self.menuBar windowNumber]];
    }
}

- (void)repositionMenuBarAfterScreenChange
{
    /* Same ordering as in screenParametersChanged:: clear the struts first,
       reposition, then re-apply them.  The geometry is read again: a burst
       of RandR changes can still have been settling at the first pass. */
    [self removeMenuBarStruts];
    [self refreshScreenGeometry];
    [self positionMenuBarWindow];
    [self applyMenuBarDockAndStrutProperties];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    MENU_PROFILE_BEGIN(applicationDidFinishLaunching);
    
    NSDebugLLog(@"gwcomp", @"MenuController: Application did finish launching");
    
    [self.menuBar orderFront:self];
    [self setupWindowMonitoring];
    
    NSDebugLLog(@"gwcomp", @"MenuController: Application setup complete");
#if MENU_PROFILING
    [self startCPUUsageLogging];
#endif
    
    // Register D-Bus service immediately - run loop is active
    NSDebugLLog(@"gwcomp", @"MenuController: Registering D-Bus service now...");
    
    // Call directly instead of using dispatch_async - the main queue might not process async blocks reliably
    [self registerDBusServiceWhenReady];

    /* Where powerd decides when the display sleeps, the session has to
       switch it; Menu runs for the whole session, so it does that. */
    if ([EnergyPMSet isAvailable]) {
        [[EnergyDisplaySleepFollower sharedFollower] start];
    }

    // Deferred so the alert's modal loop does not hold up the rest of the launch
    [self performSelector:@selector(warnAboutWrongMenuInterfaceStyle)
               withObject:nil
               afterDelay:0.0];
    
    MENU_PROFILE_END(applicationDidFinishLaunching);
}

/* The theme sets the Macintosh style; a user default naming another one
   overrides it, and with the Windows95 style the search results menu is never
   put on screen (NSMenu skips ordering front top-level menus).  Without a
   visible warning that failure looks like a broken search. */
- (void)warnAboutWrongMenuInterfaceStyle
{
    if (NSInterfaceStyleForKey(@"NSMenuInterfaceStyle", nil) == NSMacintoshInterfaceStyle) {
        return;
    }

    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:@"NSMenuInterfaceStyle"];
    NSLog(@"MenuController: NSMenuInterfaceStyle is %@, expected NSMacintoshInterfaceStyle", value);
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Wrong menu interface style", @"Alert title for a wrong NSMenuInterfaceStyle")];
    [alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"The default NSMenuInterfaceStyle is set to %@, but menus need NSMacintoshInterfaceStyle. Menus, including the search results, may not appear. Remove the default with:\n\ndefaults delete NSGlobalDomain NSMenuInterfaceStyle\n\nand restart Menu.", @"Alert text for a wrong NSMenuInterfaceStyle"), value ? value : @"(set by the theme)"]];
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert runModal];
}

#if MENU_PROFILING
- (void)startCPUUsageLogging
{
    struct rusage usage;

    if (getrusage(RUSAGE_SELF, &usage) != 0) {
        NSDebugLLog(@"gwcomp", @"MenuController: Failed to initialize CPU usage logging");
        return;
    }

        [self stopCPUUsageLogging];
    self.lastCpuUsageSampleWallTime = [NSDate timeIntervalSinceReferenceDate];
    self.lastCpuUsageSampleUserTime = MenuControllerTimevalToSeconds(usage.ru_utime);
    self.lastCpuUsageSampleSystemTime = MenuControllerTimevalToSeconds(usage.ru_stime);
        self.cpuUsageLogTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                                                                                         target:self
                                                                                                                     selector:@selector(logCPUUsageSample:)
                                                                                                                     userInfo:nil
                                                                                                                        repeats:YES];
        MenuAddTimerToRunLoop(self.cpuUsageLogTimer, [NSRunLoop mainRunLoop]);
}

- (void)stopCPUUsageLogging
{
    if (self.cpuUsageLogTimer) {
        [self.cpuUsageLogTimer invalidate];
        self.cpuUsageLogTimer = nil;
    }
}

- (void)logCPUUsageSample:(NSTimer *)timer
{
    (void)timer;

    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage) != 0) {
        return;
    }

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSTimeInterval userTime = MenuControllerTimevalToSeconds(usage.ru_utime);
    NSTimeInterval systemTime = MenuControllerTimevalToSeconds(usage.ru_stime);
    NSTimeInterval wallDelta = now - self.lastCpuUsageSampleWallTime;
    NSTimeInterval userDelta = userTime - self.lastCpuUsageSampleUserTime;
    NSTimeInterval systemDelta = systemTime - self.lastCpuUsageSampleSystemTime;
    NSTimeInterval cpuDelta = userDelta + systemDelta;

    if (wallDelta > 0) {
        double cpuPercent = (cpuDelta / wallDelta) * 100.0;
        unsigned long activeWindowId = [[WindowMonitor sharedMonitor] getActiveWindow];
        unsigned long shownWindowId = self.appMenuWidget ? self.appMenuWidget.currentWindowId : 0UL;
        /* Track how many GNUstep windows have cached menus: this must stay
           bounded.  Growth across a long session indicates windows closing
           without unregistering (crash/no DO unregister); the importer's
           reconcileMenusWithLiveWindows: sweep purges those. */
        NSUInteger cachedMenuCount = [GNUStepMenuImporter cachedMenuCount];
        if (wallDelta > 1.5) {
            NSLog(@"[CPU] delayed sample last %.2fs total=%.2f%% user=%.2fms sys=%.2fms active=0x%lx shown=0x%lx menus=%lu",
                  wallDelta,
                  cpuPercent,
                  userDelta * 1000.0,
                  systemDelta * 1000.0,
                  activeWindowId,
                  shownWindowId,
                  (unsigned long)cachedMenuCount);
        } else {
            NSLog(@"[CPU] last %.2fs total=%.2f%% user=%.2fms sys=%.2fms active=0x%lx shown=0x%lx menus=%lu",
                  wallDelta,
                  cpuPercent,
                  userDelta * 1000.0,
                  systemDelta * 1000.0,
                  activeWindowId,
                  shownWindowId,
                  (unsigned long)cachedMenuCount);
        }
    }

    self.lastCpuUsageSampleWallTime = now;
    self.lastCpuUsageSampleUserTime = userTime;
    self.lastCpuUsageSampleSystemTime = systemTime;
}
#endif

- (void)registerDBusServiceWhenReady
{
    NSDebugLLog(@"gwcomp", @"MenuController: ===== Registering D-BUS SERVICE =====");
    
    // Get the canonical handler
    id<MenuProtocolHandler> canonicalHandler = [[MenuProtocolManager sharedManager] handlerForType:MenuProtocolTypeCanonical];
    
    if (canonicalHandler && [canonicalHandler respondsToSelector:@selector(registerService)]) {
        BOOL result = [(id)canonicalHandler registerService];
        
        if (result) {
            NSDebugLLog(@"gwcomp", @"MenuController: ===== Successfully registered D-Bus service - Menu is now VISIBLE =====");
            // Advertise global menu support via X11 so applications know to register their menus
            BOOL advertised = [MenuUtils advertiseGlobalMenuSupport];
            if (advertised) {
                NSDebugLLog(@"gwcomp", @"MenuController: Advertised global menu support on X11 root window");
            } else {
                NSDebugLLog(@"gwcomp", @"MenuController: Failed to advertise global menu support on X11 root window");
            }
        } else {
            NSDebugLLog(@"gwcomp", @"MenuController: Warning - failed to register D-Bus service");
        }
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: WARNING - canonical handler not available or doesn't have registerService");
    }
}

#pragma mark - Power key (short/long press)

/* Long-press threshold for the hardware power key. */
#define POWER_KEY_LONG_PRESS 5.0

/* Power key pressed: start a long-press timer.  If the key is released
 * before the timer fires it is a short press (shutdown confirmation); if
 * the timer fires the user held the key (immediate shutdown). */
- (void)_xf86PowerKeyPressed
{
    if (self.powerKeyTimer) {
        [self.powerKeyTimer invalidate];
    }
    self.powerKeyTriggered = NO;
    self.powerKeyTimer = [NSTimer scheduledTimerWithTimeInterval:POWER_KEY_LONG_PRESS
                                                          target:self
                                                        selector:@selector(powerKeyLongPressTimerFired:)
                                                        userInfo:nil
                                                         repeats:NO];
    NSDebugLLog(@"gwcomp", @"MenuController: Power key pressed, started long-press timer (%.1fs)", POWER_KEY_LONG_PRESS);
}

/* Power key released: if the long-press timer is still active it was a
 * short press - show the shutdown confirmation.  If the long press already
 * triggered, just reset the state. */
- (void)_xf86PowerKeyReleased
{
    if (self.powerKeyTimer) {
        [self.powerKeyTimer invalidate];
        self.powerKeyTimer = nil;
        self.powerKeyTriggered = NO;
        [self showShutdownConfirmation];
    } else if (self.powerKeyTriggered) {
        self.powerKeyTriggered = NO;
    }
}

/* Long press: shut down immediately without asking. */
- (void)powerKeyLongPressTimerFired:(NSTimer *)timer
{
    self.powerKeyTimer = nil;
    self.powerKeyTriggered = YES;
    NSDebugLLog(@"gwcomp", @"MenuController: Power key long-press detected: shutting down");
    [SystemActions executeShutdown];
}

/* Confirms the shutdown with the same dialog the menu uses, then shuts
 * down. */
- (void)showShutdownConfirmation
{
    NSString *title = NSLocalizedString(@"Shut Down", nil);
    NSString *message = NSLocalizedString(@"Are you sure you want to quit\nall applications and shut down now?", nil);
    NSDebugLLog(@"gwcomp", @"MenuController: Power key short press - showing shutdown confirmation");

    /* Defer so the modal appears after any menu closes, mirroring the
     * menu path. */
    NSDictionary *info = @{
        @"title": title,
        @"message": message,
        @"action": @"shutdown"
    };
    [self performSelector:@selector(showPowerActionConfirmation:)
               withObject:info
               afterDelay:0.15];
}

/* Shows the confirmation dialog for a power action and executes it on
 * confirmation (shared with the power key path). */
- (void)showPowerActionConfirmation:(NSDictionary *)info
{
    NSString *title = [info objectForKey:@"title"];
    NSString *message = [info objectForKey:@"message"];
    NSString *actionType = [info objectForKey:@"action"];

    if (NSRunAlertPanel(title, message, title, NSLocalizedString(@"Cancel", nil), nil)) {
        NSDebugLLog(@"gwcomp", @"MenuController: User confirmed %@", actionType);
        if ([actionType isEqualToString:@"shutdown"]) {
            [SystemActions executeShutdown];
        } else if ([actionType isEqualToString:@"restart"]) {
            [SystemActions executeRestart];
        } else {
            [SystemActions executeLogout];
        }
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: User cancelled %@", actionType);
    }
}

#pragma mark - Power key (evdev)

/* The X server does not reliably deliver the physical power button to the
 * root window grab (the keycode/keysym mapping differs per input device), so
 * read KEY_POWER directly from the kernel input devices instead. */
- (void)startPowerKeyMonitor
{
#ifdef __linux__
    _powerKeyFDCount = 0;
    memset(_powerKeyFDs, -1, sizeof(_powerKeyFDs));

    // Scan /proc/bus/input/devices for devices that report KEY_POWER (116)
    FILE *fp = fopen("/proc/bus/input/devices", "r");
    if (!fp) return;
    char line[512];
    BOOL hasPower = NO;
    int eventNum = -1;
    while (fgets(line, sizeof(line), fp)) {
        if (strncmp(line, "N: Name=", 8) == 0) {
            hasPower = NO;
            eventNum = -1;
        } else if (strncmp(line, "B: KEY=", 7) == 0) {
            // Check for KEY_POWER (116) in the key bitmap
            unsigned long bits[8] = {0};
            char *p = line + 7;
            for (int i = 0; i < 8 && *p; i++) {
                bits[i] = strtoul(p, &p, 16);
            }
            unsigned long word = bits[116 / (sizeof(long) * 8)];
            unsigned long bit = 1UL << (116 % (sizeof(long) * 8));
            if (word & bit) {
                hasPower = YES;
            }
        } else if (strncmp(line, "H: Handlers=", 12) == 0) {
            char *h = line + 12;
            char *tok = strtok(h, " \t\n");
            while (tok) {
                if (strncmp(tok, "event", 5) == 0) {
                    eventNum = atoi(tok + 5);
                }
                tok = strtok(NULL, " \t\n");
            }
        } else if (line[0] == '\n' && hasPower && eventNum >= 0) {
            // Found a device with the power key
            char path[64];
            snprintf(path, sizeof(path), "/dev/input/event%d", eventNum);
            /* O_NONBLOCK: the drain loop below reads until EAGAIN and
             * must never block in read(). */
            int fd = open(path, O_RDONLY | O_NONBLOCK);
            if (fd >= 0) {
                _powerKeyFDs[_powerKeyFDCount++] = fd;
            }
            hasPower = NO;
            eventNum = -1;
            if (_powerKeyFDCount >= 16) break;
        }
    }
    fclose(fp);

    if (_powerKeyFDCount == 0) return;

    _powerKeyMonitorRunning = YES;
    _powerKeyThread = [[NSThread alloc] initWithTarget:self
                                              selector:@selector(_powerKeyMonitorThread)
                                                object:nil];
    [_powerKeyThread start];
#else
    NSDebugLLog(@"gwcomp", @"MenuController: Power key evdev monitor not available on this platform");
#endif
}

- (void)_powerKeyMonitorThread
{
#ifdef __linux__
    @autoreleasepool {
        struct pollfd fds[16];
        int nfds = 0;
        for (int i = 0; i < _powerKeyFDCount; i++) {
            fds[nfds].fd = _powerKeyFDs[i];
            fds[nfds].events = POLLIN;
            fds[nfds].revents = 0;
            nfds++;
        }

        /* If no devices are available, exit immediately - poll() with nfds=0
         * returns 0 immediately, spinning the loop forever at 100% CPU. */
        if (nfds == 0) {
            NSDebugLLog(@"gwcomp", @"MenuController: No power-key evdev devices - not starting monitor");
            return;
        }

        while (_powerKeyMonitorRunning) {
            /* One pool per pass: the loop only ends with the session, so a
               pool around it would never be drained. */
            @autoreleasepool {
                int ret = poll(fds, nfds, 1000);
                if (ret < 0) {
                    if (errno == EINTR) continue;
                    break;
                }
                if (ret == 0) continue;

                BOOL anyValidFD = NO;
                for (int i = 0; i < nfds; i++) {
                    if (fds[i].fd < 0) continue;
                    anyValidFD = YES;
                    /* A deleted/replaced input device leaves its fd permanently
                     * readable with POLLHUP/POLLERR, so poll() returns immediately
                     * and the loop busy-spins at 100% CPU.  Drain any pending
                     * events first (a power-key RELEASE may still be queued - if
                     * it is lost while the long-press timer runs, the timer fires
                     * and shuts the machine down without asking), then close the
                     * dead fd and stop polling the slot (poll() ignores entries
                     * with fd < 0). */
                    if (fds[i].revents & (POLLHUP | POLLERR | POLLNVAL)) {
                        if (fds[i].revents & POLLIN) {
                            struct input_event ev;
                            while (read(fds[i].fd, &ev, sizeof(ev)) == sizeof(ev)) {
                                if (ev.type == EV_KEY && ev.code == KEY_POWER) {
                                    if (ev.value == 1) {
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                            [self _xf86PowerKeyPressed];
                                        });
                                    } else if (ev.value == 0) {
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                            [self _xf86PowerKeyReleased];
                                        });
                                    }
                                }
                            }
                        }
                        close(fds[i].fd);
                        _powerKeyFDs[i] = -1;
                        fds[i].fd = -1;
                        continue;
                    }
                    if (fds[i].revents & POLLIN) {
                        struct input_event ev;
                        /* fd is O_NONBLOCK: drain until EAGAIN.  Never spin on
                         * error - a non-EAGAIN failure just ends the drain and
                         * the next poll() iteration reports HUP/ERR. */
                        while (read(fds[i].fd, &ev, sizeof(ev)) == sizeof(ev)) {
                            if (ev.type == EV_KEY && ev.code == KEY_POWER && ev.value == 1) {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    [self _xf86PowerKeyPressed];
                                });
                            } else if (ev.type == EV_KEY && ev.code == KEY_POWER && ev.value == 0) {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    [self _xf86PowerKeyReleased];
                                });
                            }
                        }
                    }
                }
                /* All monitored fds are dead (POLLHUP/POLLERR closed them all).
                 * Calling poll() with all -1 fds returns 0 immediately, spinning
                 * the CPU at 100%.  Detect this and exit the thread cleanly. */
                if (!anyValidFD) {
                    NSDebugLLog(@"gwcomp", @"MenuController: All power-key evdev fds dead - stopping monitor");
                    break;
                }
            }
        }

        // Cleanup FDs
        for (int i = 0; i < _powerKeyFDCount; i++) {
            if (_powerKeyFDs[i] >= 0) {
                close(_powerKeyFDs[i]);
                _powerKeyFDs[i] = -1;
            }
        }
    }
#endif
}

- (void)_stopPowerKeyMonitor
{
    _powerKeyMonitorRunning = NO;
    _powerKeyThread = nil;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    NSDebugLLog(@"gwcomp", @"MenuController: Application will terminate");
#if MENU_PROFILING
    [self stopCPUUsageLogging];
#endif
    
    // Unload menu extras first
    if (self.menuExtraManager) {
        NSDebugLLog(@"gwcomp", @"MenuController: Unloading menu extras...");
        [self.menuExtraManager unloadAllMenuExtras];
        self.menuExtraManager = nil;
    }
    
    // Stop the power key evdev monitor
    [self _stopPowerKeyMonitor];

    // Clean up global shortcuts
    NSDebugLLog(@"gwcomp", @"MenuController: Cleaning up global shortcuts...");
    [[X11ShortcutManager sharedManager] cleanup];
    
    // Stop window monitoring
    NSDebugLLog(@"gwcomp", @"MenuController: Stopping window monitoring...");
    [self.windowMonitor stopMonitoring];
    self.windowMonitor = nil;

    [[NSNotificationCenter defaultCenter] removeObserver:self];
    
    [[MenuProtocolManager sharedManager] cleanup];
    
    self.protocolManager = nil;
    
    self.roundedCornersView = nil;
}

- (void)createMenuBar
{
    NSDebugLLog(@"gwcomp", @"MenuController: ===== CREATING MENU BAR =====");
    /* Raw theme height: GNUstep multiplies the window frame by the scale
     * factor at creation, so the resulting device height is 22 * sf. */
    const CGFloat menuBarHeight = [[GSTheme theme] menuBarHeight];
    NSDebugLLog(@"gwcomp", @"MenuController: Menu bar height: %.0f", menuBarHeight);
    
    NSRect rect;
    NSColor *color;
    NSFont *menuFont = [NSFont menuBarFontOfSize:0];
    NSMutableDictionary *attributes;
    
    attributes = [NSMutableDictionary new];
    [attributes setObject:menuFont forKey:NSFontAttributeName];
    
    [self refreshScreenGeometry];
    /* The bar's views are sized in points (the window's user space). */
    const CGFloat contentW = _barGeometry.contentSize.width;

    color = [self backgroundColor];
    NSDebugLLog(@"gwcomp", @"MenuController: Background color: %@", color);
        
    // Creation of the menuBar at the TOP of the screen (GNUstep coordinates: bottom-left origin)
    // Use screenFrame.origin to handle multi-monitor setups where the primary screen
    // origin may be non-zero in the virtual desktop coordinate space.
    // initWithContentRect: scales the size by GSScaleFactor but takes the
    // origin in device pixels, so the size is given in points here.
    rect = NSMakeRect(NSMinX(_barGeometry.windowFrame),
                      NSMinY(_barGeometry.windowFrame),
                      contentW, menuBarHeight);
    NSDebugLLog(@"gwcomp", @"MenuController: Menu bar rect: %.0f,%.0f %.0fx%.0f",
          rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
    
    self.menuBar = [[MenuBarWindow alloc] initWithContentRect:rect
                                          styleMask:NSBorderlessWindowMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    NSDebugLLog(@"gwcomp", @"MenuController: Created NSWindow: %@", self.menuBar);
    
    [self.menuBar setTitle:@"Menu"];
    [self.menuBar setBackgroundColor:[NSColor clearColor]];
    [self.menuBar setOpaque:NO];
    [self.menuBar setAlphaValue:1.0];
    [self.menuBar setLevel:NSMainMenuWindowLevel + 1]; // Higher than main menu, but not floating
    [self.menuBar setCanHide:NO];
    [self.menuBar setHidesOnDeactivate:NO];
    [self.menuBar setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces |
                                   NSWindowCollectionBehaviorStationary];
    
    NSDebugLLog(@"gwcomp", @"MenuController: Configured window properties");
    
    // Reserve top-of-screen work area directly on the actual menu bar window.
    [self applyMenuBarDockAndStrutProperties];

    // Position the window one menu height above the screen for animation effect
    [self.menuBar setFrameTopLeftPoint:NSMakePoint(self.screenFrame.origin.x,
                                                    self.screenFrame.origin.y + self.screenSize.height + menuBarHeight)];
    NSDebugLLog(@"gwcomp", @"MenuController: Window positioned above screen for animation slide-in");
    
    // Create the main menu bar view that draws the background
    self.menuBarView = [[MenuBarView alloc] initWithFrame:NSMakeRect(0, 0, contentW, menuBarHeight)];
    NSDebugLLog(@"gwcomp", @"MenuController: Created MenuBarView: %@", self.menuBarView);
    
    // Create app menu widget for displaying menus - leave space for menu extras on right
    // Menu extra width is computed dynamically from loaded bundles below.
    // First, create and load the MenuExtraManager to know the total width.
    NSDebugLLog(@"gwcomp", @"MenuController: Creating MenuExtraManager");
    self.menuExtraManager = [[MenuExtraManager alloc] initWithScreenWidth:contentW
                                                             menuBarHeight:menuBarHeight];
    [self.menuExtraManager loadMenuExtras];
    NSDebugLLog(@"gwcomp", @"MenuController: MenuExtraManager items loaded");

    // Create the extras menu view (horizontal NSMenuView)
    NSView *extrasMenuView = [self.menuExtraManager createExtrasMenuView];
    CGFloat extrasMenuWidth = [self.menuExtraManager extrasMenuWidth];
    NSDebugLLog(@"gwcomp", @"MenuController: Extras menu view width: %.0f", extrasMenuWidth);

    // Position extras a margin in from the right edge of the menu bar
    [extrasMenuView setFrame:NSMakeRect(contentW - extrasMenuWidth
                                        - GSExtrasEdgeMargin, 0,
                                        extrasMenuWidth, menuBarHeight)];

    // An extra that comes and goes changes the width the app titles get
    self.menuExtraManager.layoutDelegate = self;

    // Observe extras layout changes so we can resize AppMenuWidget
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(extrasEnabledSetDidChange:)
                                                 name:@"GSMenuExtraEnabledSetDidChange"
                                               object:self.menuExtraManager];

    // Re-run the title/extras layout decision whenever the active window's
    // menu changes - a different application can have a very different
    // number and length of top-level menus. object:nil because
    // AppMenuWidget does not exist yet at this point in setup; only one
    // instance is ever created.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appMenuWidgetDidRebuildMenu:)
                                                 name:AppMenuWidgetDidRebuildMenuNotification
                                               object:nil];

    // Give the app menu widget the remaining space
    CGFloat menuWidgetWidth = contentW - extrasMenuWidth - 8;
    self.appMenuWidget = [[AppMenuWidget alloc] initWithFrame:NSMakeRect(0, 0, menuWidgetWidth, menuBarHeight)];
    NSDebugLLog(@"gwcomp", @"MenuController: AppMenuWidget created successfully");
    
    NSDebugLLog(@"gwcomp", @"MenuController: Setting up protocol manager connection");
    // Set up the AppMenuWidget with the protocol manager
    [self.appMenuWidget setProtocolManager:[MenuProtocolManager sharedManager]];
    [(MenuBarWindow *)self.menuBar setPressListener:self.appMenuWidget];
    NSDebugLLog(@"gwcomp", @"MenuController: Protocol manager connected to AppMenuWidget");
    
    // Update all protocol handlers with the AppMenuWidget reference
    [[MenuProtocolManager sharedManager] updateAllHandlersWithAppMenuWidget:self.appMenuWidget];
    NSDebugLLog(@"gwcomp", @"MenuController: All protocol handlers notified of AppMenuWidget");
    
    NSDebugLLog(@"gwcomp", @"MenuController: Checking appMenuWidget before NSLog...");
    if (self.appMenuWidget) {
        NSDebugLLog(@"gwcomp", @"MenuController: appMenuWidget is valid");
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: appMenuWidget is nil!");
    }
    
    // NSLog(@"MenuController: Created AppMenuWidget with width %.0f at address %p", menuWidgetWidth, self.appMenuWidget);
    NSDebugLLog(@"gwcomp", @"MenuController: Skipping potentially problematic NSLog");
    
    // Remove the Action Search icon from the menu bar (search remains accessible via Command menu)
    
    // probono: Create rounded corners view for black top corners like in old/src/mainwindow.cpp
    // Position it at the top of the menu bar, with height enough for the corner radius effect
    CGFloat cornerHeight = 10.0; // 2 * corner radius (5px)
    self.roundedCornersView = [[RoundedCornersView alloc] initWithFrame:NSMakeRect(0, menuBarHeight - cornerHeight, contentW, cornerHeight)];
    
    // Add MenuBarView as the background (spans full width)
    [[self.menuBar contentView] addSubview:self.menuBarView];
    
    // Add AppMenuWidget and extras menu view as children of MenuBarView (on top of the background)
    [self.menuBarView addSubview:self.appMenuWidget];
    
    // Add the extras menu view and start update timers
    [self.menuBarView addSubview:extrasMenuView];
    [self.menuExtraManager startUpdateTimers];
    NSDebugLLog(@"gwcomp", @"MenuController: Added extras menu view as child of MenuBarView");
    
    // Finally add rounded corners on top of everything
    [[self.menuBar contentView] addSubview:self.roundedCornersView];

    // Show the window and slide it in from above with animation
    [self.menuBar makeKeyAndOrderFront:self];
    [self.menuBar orderFront:self];
    // Re-apply several times after mapping so WMs that process struts only after
    // specific map/property transitions reliably observe the reservation.
    [self performSelector:@selector(applyMenuBarDockAndStrutProperties) withObject:nil afterDelay:0.05];
    [self performSelector:@selector(applyMenuBarDockAndStrutProperties) withObject:nil afterDelay:0.2];
    [self performSelector:@selector(applyMenuBarDockAndStrutProperties) withObject:nil afterDelay:0.5];
    [self performSelector:@selector(applyMenuBarDockAndStrutProperties) withObject:nil afterDelay:1.0];
    [self performSelector:@selector(applyMenuBarDockAndStrutProperties) withObject:nil afterDelay:2.0];

    /* One round trip for all the grabs instead of several per shortcut,
       taken while the server still maps the bar: a shortcut another
       program holds is dropped quietly when the batch ends. */
    X11ShortcutManager *shortcuts = [X11ShortcutManager sharedManager];
    [shortcuts beginGrabBatch];
    @try {
        // NOTE: What we call "Cmd" here is actually the "Alt" key technically but we refer to it as "Cmd" in the UI
        [self registerGlobalShortcut:@"alt+space"
                               title:@"Toggle Action Search"
                                 key:@" "
                           modifiers:NSCommandKeyMask
                              target:[ActionSearchController sharedController]
                              action:@selector(toggleSearch:)];
        [self registerGlobalShortcut:@"alt+shift+Escape"
                               title:@"Force Quit"
                                 key:@"\033"
                           modifiers:NSCommandKeyMask | NSShiftKeyMask
                              target:self
                              action:@selector(showForceQuitPanel:)];

        _mediaKeyController = [[MediaKeyController alloc] initWithShortcutManager:shortcuts];
    } @finally {
        [shortcuts endGrabBatch];
    }

    /* Started here, not by the Media extra, because the hub is also what
       serves the same commands to programs that ask over Distributed
       Objects: it must be there whether or not the extra is shown, and
       whether or not libdbus is (where it is not, it steers the native
       player alone). */
    NSDebugLLog(@"gwcomp", @"MenuController: Starting the media hub");
    _mediaHub = [MediaHub sharedHub];

    // Register the hardware power key (XF86PowerOff).  A short press shows the
    // shutdown confirmation; a long press (> POWER_KEY_LONG_PRESS) shuts down
    // immediately.  This used to live in the Workspace.
    X11ShortcutManager *pwrMgr = [X11ShortcutManager sharedManager];
    if (pwrMgr) {
        [pwrMgr registerXF86Key:XF86XK_PowerOff
                         target:self
                         action:@selector(_xf86PowerKeyPressed)
                  releaseTarget:self
                  releaseAction:@selector(_xf86PowerKeyReleased)];
        NSDebugLLog(@"gwcomp", @"MenuController: Registered power key (XF86PowerOff)");
    }

    // The physical power button is not reliably delivered to the X11 grab on
    // every machine, so also monitor it directly via evdev (KEY_POWER).  The
    // X11 registration above stays as a secondary path.
    [self startPowerKeyMonitor];

    // The slide-in starts from a run loop timer, not a block on the main
    // dispatch queue: this runs before the run loop does, and on FreeBSD such
    // early main-queue blocks were seen not to run, which left the bar hidden.
    [NSTimer scheduledTimerWithTimeInterval:0.001  // Start almost immediately
                                     target:self
                                   selector:@selector(animateMenuSlideIn)
                                   userInfo:nil
                                    repeats:NO];
    NSDebugLLog(@"gwcomp", @"MenuController: Window shown, menu will slide in immediately (using NSTimer for compatibility)");

    // Observe screen resolution/layout changes so we can reposition the menu bar.
    // Registered here (after creation) rather than in init, to avoid interfering
    // with startup if RRScreenChangeNotify events arrive before the menu exists.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(screenParametersChanged:)
                                                 name:NSApplicationDidChangeScreenParametersNotification
                                               object:nil];

    // React live to GSScaleFactor changes.  GNUstep only posts
    // NSUserDefaultsDidChangeNotification for changes made in this process,
    // so instead poll: synchronize re-reads external writes, then diff
    // against the last seen value so unrelated changes are ignored.
    [NSTimer scheduledTimerWithTimeInterval:1.0
                                     target:self
                                   selector:@selector(checkScaleFactor:)
                                   userInfo:nil
                                    repeats:YES];
}

/* Registers a desktop-wide shortcut that Menu handles itself, independent of
 * the application that is in front.  Failing to get it is shown to the user
 * because the shortcut would otherwise silently do nothing. */
/* The Force Quit panel is built the first time it is asked for: building
   it at start held up the menu bar's slide-in. */
- (void)showForceQuitPanel:(id)sender
{
    [[ForceQuitPanelController sharedController] showPanel:sender];
}

- (void)registerGlobalShortcut:(NSString *)shortcut
                         title:(NSString *)title
                           key:(NSString *)key
                     modifiers:(NSUInteger)modifiers
                        target:(id)target
                        action:(SEL)action
{
    X11ShortcutManager *mgr = [X11ShortcutManager sharedManager];
    if (!mgr) {
        NSDebugLLog(@"gwcomp", @"MenuController: Warning - cannot register %@ because X11ShortcutManager is unavailable", shortcut);
        return;
    }
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [item setKeyEquivalentModifierMask:modifiers];
    // Register directly to call the target without DBus
    if ([mgr registerDirectShortcutForMenuItem:item target:target action:action]) {
        NSDebugLLog(@"gwcomp", @"MenuController: Registered global shortcut %@ for %@", shortcut, title);
        return;
    }

    NSLog(@"MenuController: Failed to register %@ as global shortcut", shortcut);
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Cannot register global shortcut", @"Alert title for shortcut failure")];
    [alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"Menu.app failed to register the %@ global shortcut. Please check for conflicts or permissions.", @"Alert text for shortcut failure"), shortcut]];
    [alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
    [alert setAlertStyle:NSWarningAlertStyle];
    // Run non-modally to avoid blocking the app startup
    [alert beginSheetModalForWindow:self.menuBar completionHandler:nil];
}

- (void)setupMenuBar
{
    /* GNUstep loads the defaults lazily; synchronize up front so the first
     * GSScaleFactor read (used when creating the menu bar below) sees the
     * externally-written value instead of a stale one. */
    [[NSUserDefaults standardUserDefaults] synchronize];
    MenuControllerLastScaleFactor = [[NSUserDefaults standardUserDefaults] floatForKey:@"GSScaleFactor"];
    if (MenuControllerLastScaleFactor == 0.0)
        MenuControllerLastScaleFactor = 1.0;

    NSDebugLLog(@"gwcomp", @"MenuController: Setting up menu bar using createMenuBar method");
    [self createMenuBar];
    NSDebugLLog(@"gwcomp", @"MenuController: Menu bar setup complete at %.0f,%.0f %.0fx%.0f", self.screenFrame.origin.x, self.screenFrame.origin.y, self.screenSize.width, [[GSTheme theme] menuBarHeight]);
    NSDebugLLog(@"gwcomp", @"MenuController: Setting up X11 window monitoring");
    [self setupWindowMonitoring];
    NSDebugLLog(@"gwcomp", @"MenuController: Initializing protocol scanning");
    [self initializeProtocols];
}

- (void)updateActiveWindow
{
    MENU_PROFILE_BEGIN(updateActiveWindow);

    // Get the currently active window and update app menu
    if (self.appMenuWidget) {
        [self.appMenuWidget updateForActiveWindow];
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: self.appMenuWidget is nil");
    }

    MENU_PROFILE_END(updateActiveWindow);
}

- (void)initializeProtocols
{
    MENU_PROFILE_BEGIN(initializeProtocols);

    NSDebugLLog(@"gwcomp", @"MenuController: Initializing all menu protocols...");
    
    NSDebugLLog(@"gwcomp", @"MenuController: About to call initializeAllProtocols...");
    if (![[MenuProtocolManager sharedManager] initializeAllProtocols]) {
        NSDebugLLog(@"gwcomp", @"MenuController: Failed to initialize menu protocols - continuing anyway");
        self.dbusFileDescriptor = -1;
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: Menu protocols initialized successfully");
        
        // Get the DBus file descriptor for X11 event loop integration
        self.dbusFileDescriptor = [[MenuProtocolManager sharedManager] getDBusFileDescriptor];
        if (self.dbusFileDescriptor >= 0) {
            NSDebugLLog(@"gwcomp", @"MenuController: Got DBus file descriptor %d for event loop integration", self.dbusFileDescriptor);
            
            // Create NSFileHandle for DBus file descriptor monitoring
            self.dbusFileHandle = [[NSFileHandle alloc] initWithFileDescriptor:self.dbusFileDescriptor closeOnDealloc:NO];
            if (self.dbusFileHandle) {
                NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
                [center addObserver:self
                           selector:@selector(dbusFileDescriptorReady:)
                               name:NSFileHandleDataAvailableNotification
                             object:self.dbusFileHandle];
                [self.dbusFileHandle waitForDataInBackgroundAndNotify];
                NSDebugLLog(@"gwcomp", @"MenuController: DBus file descriptor integrated into notification system");
            } else {
                NSDebugLLog(@"gwcomp", @"MenuController: Failed to create NSFileHandle for DBus file descriptor");
            }
            
            NSDebugLLog(@"gwcomp", @"MenuController: Event loop integration setup complete");
        } else {
            NSDebugLLog(@"gwcomp", @"MenuController: Failed to get DBus file descriptor");
        }
        
        // Set up timer-based D-Bus polling ONLY as fallback when fd monitoring is unavailable
        if (!self.dbusFileHandle) {
            self.dbusPollingTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                                      target:self
                                                                    selector:@selector(pollDBusMessages:)
                                                                    userInfo:nil
                                                                     repeats:YES];
            NSDebugLLog(@"gwcomp", @"MenuController: D-Bus polling timer set up as fallback (2s interval)");
        } else {
            NSDebugLLog(@"gwcomp", @"MenuController: Using fd-based monitoring, no polling timer needed");
        }
    }
    
    // Set the app menu widget reference
    if (self.appMenuWidget) {
        [[MenuProtocolManager sharedManager] setAppMenuWidget:self.appMenuWidget];
        NSDebugLLog(@"gwcomp", @"MenuController: Set up connection between MenuProtocolManager and AppMenuWidget");
    }
    
    // D-Bus will continue initializing via the file descriptor monitoring on the main thread
    // The run loop will handle D-Bus messages asynchronously without blocking the UI
    // This ensures thread safety - D-Bus is NOT thread-safe and must run on main thread only
    NSDebugLLog(@"gwcomp", @"MenuController: D-Bus initialization will continue via main thread run loop");
    NSDebugLLog(@"gwcomp", @"MenuController: File descriptor monitoring will handle D-Bus messages asynchronously");

    MENU_PROFILE_END(initializeProtocols);
}

- (void)createProtocolManager
{
    NSDebugLLog(@"gwcomp", @"MenuController: Creating MenuProtocolManager...");
    self.protocolManager = [MenuProtocolManager sharedManager];
    
    // Register both Canonical and GTK protocol handlers
    GNUStepMenuImporter *gnustepHandler = [[GNUStepMenuImporter alloc] init];
    DBusMenuImporter *canonicalHandler = [[DBusMenuImporter alloc] init];
    GTKMenuImporter *gtkHandler = [[GTKMenuImporter alloc] init];
    
    [self.protocolManager registerProtocolHandler:gnustepHandler forType:MenuProtocolTypeGNUstep];
    [self.protocolManager registerProtocolHandler:canonicalHandler forType:MenuProtocolTypeCanonical];
    [self.protocolManager registerProtocolHandler:gtkHandler forType:MenuProtocolTypeGTK];
    
    NSDebugLLog(@"gwcomp", @"MenuController: Registered GNUstep, Canonical, and GTK protocol handlers");
    NSDebugLLog(@"gwcomp", @"MenuController: createProtocolManager COMPLETED");
}

- (void)setupWindowMonitoring
{
    NSDebugLLog(@"gwcomp", @"MenuController: Setting up window monitoring");
    
    // Start GCD-based window monitoring (event-driven, zero-polling)
    if ([self.windowMonitor startMonitoring]) {
        NSDebugLLog(@"gwcomp", @"MenuController: Window monitoring started successfully (GCD-based, event-driven)");
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: ERROR - Failed to start window monitoring");
        return;
    }
    
        // Observe active window changes via notification as a robust fallback
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                                                         selector:@selector(activeWindowChangedNotification:)
                                                                                                 name:WindowMonitorActiveWindowChangedNotification
                                                                                             object:nil];

        // Re-merge our _NET_SUPPORTED atoms when someone (e.g. a WM
        // reassertion timer) rewrites the root property without them.
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(rootPropertyChanged:)
                                                     name:WindowMonitorRootPropertyChangedNotification
                                                   object:nil];

        // Announce global menu support
    [self announceGlobalMenuSupport];
    
    // Perform initial update
    [self updateActiveWindow];

    // Initialize clear/last-cleared tracking to throttle repeated clears
    self.lastClearedWindowId = 0;
    self.lastClearedTime = 0;

    // Start watchdog timer to validate active window and clear menus for closed windows
    // Use a conservative interval since event-driven WindowMonitor handles real-time changes
    self.windowValidationTimer = [NSTimer scheduledTimerWithTimeInterval:5.0
                                                                  target:self
                                                                selector:@selector(windowValidationTick:)
                                                                userInfo:nil
                                                                 repeats:YES];

    /* The widget follows every viewable active window, including those the
       filtered notification above keeps back; the menu must follow an app
       switch at once. */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(viewableActiveWindowNotification:)
                                                 name:WindowMonitorViewableActiveWindowNotification
                                               object:nil];
    
    NSDebugLLog(@"gwcomp", @"MenuController: Window monitoring setup complete");
}

- (void)viewableActiveWindowNotification:(NSNotification *)notification
{
    @try {
        unsigned long activeWindow = [notification.userInfo[@"windowId"] unsignedLongValue];

        if (activeWindow == 0 || activeWindow == self.lastProcessedWindowId) {
            return;
        }
        if (self.appMenuWidget) {
            [self.appMenuWidget updateForActiveWindowId:activeWindow];
        }
        self.lastProcessedWindowId = activeWindow;
        self.lastProcessedTime = [[NSDate date] timeIntervalSince1970];
    }
    @catch (NSException *ex) {
        NSDebugLLog(@"gwcomp", @"MenuController: Exception in viewableActiveWindowNotification: %@", ex);
    }
}

- (void)activeWindowChangedNotification:(NSNotification *)notification
{
    MENU_PROFILE_BEGIN(activeWindowChangedNotification);

    NSNumber *windowIdNum = notification.userInfo[@"windowId"];
    unsigned long windowId = windowIdNum ? [windowIdNum unsignedLongValue] : 0;

    /* Track no-window → window transitions for modal recovery. */
    if (windowId == 0) {
        self.lastWindowStateWasZero = YES;
    }
    BOOL justRecoveredFromModal = self.lastWindowStateWasZero && windowId != 0;
    if (justRecoveredFromModal) {
        self.lastWindowStateWasZero = NO;
    }

    /* Fast-path dedup: same window, menu still valid, not recovering from modal. */
    if (windowId != 0 && !justRecoveredFromModal &&
        windowId == self.lastProcessedWindowId &&
        self.appMenuWidget && self.appMenuWidget.currentWindowId == windowId &&
        self.appMenuWidget.currentMenu != nil && self.appMenuWidget.menuView != nil &&
        ![self.appMenuWidget.menuView isHidden]) {
        NSDebugLLog(@"gwcomp", @"MenuController: [DEDUP-SKIP] win=0x%lx same window & menu OK", windowId);
        MENU_PROFILE_END(activeWindowChangedNotification);
        return;
    }

    /* Ignore focus on Menu.app itself - but still forward to AppMenuWidget to
       cancel any stale coalesce timer left by a transient windowId==0 event.
       The widget's handleFocusChange: will return early via isSelfWindow.

       Also match windows by PID to catch NSMenuWindow popups created by our
       own process that [NSApp windowWithWindowNumber:] does not track. */
    if (windowId != 0) {
        /* The same window is reported again while the workspace updates the
           frontmost application, several times per switch.  Whose window it
           is cannot change while it exists, and the X server never hands an
           ID from one client's range to another while that client is
           connected, so the last answer stays right. */
        static unsigned long lastCheckedWindow = 0;
        static BOOL lastCheckedWasSelf = NO;
        BOOL isSelfWindow;
        if (windowId == lastCheckedWindow) {
            isSelfWindow = lastCheckedWasSelf;
        } else {
            isSelfWindow = ([NSApp windowWithWindowNumber:windowId] != nil);
            BOOL known = isSelfWindow;
            if (!isSelfWindow) {
                pid_t owner = (pid_t)[MenuUtils getWindowPID:windowId];
                isSelfWindow = (owner == [[NSProcessInfo processInfo] processIdentifier]);
                /* A window that has no PID yet is asked again next time. */
                known = (owner > 0);
            }
            if (known) {
                lastCheckedWindow = windowId;
                lastCheckedWasSelf = isSelfWindow;
            }
        }
        if (isSelfWindow) {
            if (self.appMenuWidget) {
                [self.appMenuWidget updateForActiveWindowId:windowId];
            }
            self.lastProcessedWindowId = windowId;
            self.lastProcessedTime = [[NSDate date] timeIntervalSince1970];
            MENU_PROFILE_END(activeWindowChangedNotification);
            return;
        }
    }

    self.lastProcessedWindowId = windowId;
    self.lastProcessedTime = [[NSDate date] timeIntervalSince1970];

    /* Forward to AppMenuWidget's coalescing update path.
       The widget handles all timing, retry, and dedup internally. */
    if (self.appMenuWidget) {
        [self.appMenuWidget updateForActiveWindowId:windowId];
    }

    MENU_PROFILE_END(activeWindowChangedNotification);
}

- (void)windowValidationTick:(NSTimer *)timer
{
    MENU_PROFILE_BEGIN(windowValidationTick);

    @try {
        // Safety watchdog running on main thread to ensure menus are hidden when their windows disappear
        unsigned long activeWindow = 0;
        // Prefer asking the WindowMonitor for the active window (safe, single-threaded X11 access)
        if ([[WindowMonitor sharedMonitor] respondsToSelector:@selector(getActiveWindow)]) {
            @try {
                activeWindow = [[WindowMonitor sharedMonitor] getActiveWindow];
            }
            @catch (NSException *ex) {
                NSDebugLLog(@"gwcomp", @"MenuController: WindowMonitor getActiveWindow threw exception: %@ - treating as no active window", ex);
                activeWindow = 0;
            }
        } else {
            NSDebugLog(@"MenuController: WindowMonitor does not implement getActiveWindow - falling back to 0");
        }

        if (!self.appMenuWidget) {
            MENU_PROFILE_END(windowValidationTick);
            return;
        }

        unsigned long shownWindow = self.appMenuWidget.currentWindowId;
        if (shownWindow == 0) {
            MenuWatchdogReset(&_watchdogState);
            MENU_PROFILE_END(windowValidationTick);
            return;
        } // no menu shown

        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

        MenuWatchdogInspection inspection =
            MenuWatchdogInspectionFor(activeWindow, shownWindow,
                                      self.appMenuWidget.currentMenu != nil);
        if (inspection == MenuWatchdogInspectNothing) {
            MenuWatchdogReset(&_watchdogState);
            MENU_PROFILE_END(windowValidationTick);
            return;
        }

        // A destroyed window is cleared at once; one still there but
        // unmapped only after two ticks (see MenuWindowWatchdog.h).
        BOOL shownValid = [MenuUtils isWindowValid:shownWindow];
        BOOL shownMapped = shownValid;
        if (shownValid && inspection == MenuWatchdogInspectExistenceAndMapping) {
            shownMapped = [MenuUtils isWindowMapped:shownWindow];
        }
        if (MenuWatchdogShouldClear(&_watchdogState, shownWindow, shownValid, shownMapped)) {
            NSDebugLog(@"MenuController: Watchdog detected invalid/closed window 0x%lx - clearing menu", shownWindow);
            MenuWatchdogReset(&_watchdogState);
            [self.appMenuWidget clearMenuAndHideView];
            self.lastClearedWindowId = shownWindow;
            self.lastClearedTime = now;
            self.lastClearSuppressUntil = 0;
            MENU_PROFILE_END(windowValidationTick);
            return;
        }

        // A valid, mapped window is kept even with no active window:
        // _NET_ACTIVE_WINDOW is transiently 0 whenever the focused app
        // juggles helper windows (e.g. Chromium), and clearing then made
        // every app's menu vanish - and its shortcuts unregister - a few
        // seconds after it loaded.
    }
    @catch (NSException *ex) {
        NSDebugLLog(@"gwcomp", @"MenuController: Exception in windowValidationTick: %@", ex);
    }

    MENU_PROFILE_END(windowValidationTick);
}

- (void)announceGlobalMenuSupport
{
    NSDebugLLog(@"gwcomp", @"MenuController: Announcing global menu support via X11 properties");
    
    // Set X11 root window properties to announce that we support global menus
    // This is essential for applications to know they should export their menus
    Display *display = [MenuUtils sharedDisplay];
    if (!display) {
        NSDebugLLog(@"gwcomp", @"MenuController: Cannot open X11 display to announce global menu support");
        return;
    }
    
    Window root = DefaultRootWindow(display);

    /* Menu deliberately does not write _NET_SUPPORTING_WM_CHECK (or a
       nonstandard variant): that property identifies the window manager,
       which Menu is not, and claiming it provoked the WM's defensive
       property-reassertion timer.  Clients looking for global-menu support
       consult the AppMenu registrar on D-Bus. */

    // Merged into the WM-owned _NET_SUPPORTED property, never replacing it.
    [MenuUtils announceGlobalMenuAtomsOnRoot:root display:display];
    NSDebugLLog(@"gwcomp", @"MenuController: Merged global menu atoms into _NET_SUPPORTED and _UNITY_SUPPORTED");
    
    XSync(display, False);
    
    NSDebugLLog(@"gwcomp", @"MenuController: Global menu support announcement complete");
}

- (void)scanForNewMenus
{
    MENU_PROFILE_BEGIN(scanForNewMenus);

    NSDebugLLog(@"gwcomp", @"MenuController: Scanning for new menu services");
    
    [[MenuProtocolManager sharedManager] scanForExistingMenuServices];
    
    // Force an immediate update of the current window to check if it now has a menu
    if (self.appMenuWidget) {
        [self.appMenuWidget updateForActiveWindow];
    }

    MENU_PROFILE_END(scanForNewMenus);
}

#pragma mark - WindowMonitorDelegate

- (void)activeWindowChanged:(unsigned long)windowId
{
    MENU_PROFILE_BEGIN(activeWindowChanged);

    NSDebugLog(@"MenuController: Active window changed to 0x%lx", windowId);

    // Update app menu widget on main thread
    if (self.appMenuWidget) {
        [self.appMenuWidget updateForActiveWindowId:windowId];

        // After updating for active window, scan for menus (debounced)
        // Applications may register menus after window activation
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        if ((now - self.lastActiveWindowScanTime) > 3.0) { // Only scan once every 3 seconds max
            NSDebugLLog(@"gwcomp", @"MenuController: Active window changed, triggering scan to discover new menus");
            self.lastActiveWindowScanTime = now;
            [[MenuProtocolManager sharedManager] scanForExistingMenuServices];
        }
    }

    MENU_PROFILE_END(activeWindowChanged);
}

/* The root _NET_SUPPORTED list was rewritten without our global-menu atoms
   (e.g. by a window-manager property-reassertion timer).  Restore them.
   Rate-limited so a wipe/re-merge ping-pong cannot spin: our own merge
   triggers another PropertyNotify, which lands here and finds the atoms
   present (a no-op). */
- (void)rootPropertyChanged:(NSNotification *)notification
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - _lastMenuAtomsReassertTime < 2.0) {
        return;
    }
    _lastMenuAtomsReassertTime = now;

    if ([MenuUtils reassertGlobalMenuAtomsOnRootIfNeeded]) {
        NSDebugLLog(@"gwcomp", @"MenuController: re-merged global-menu atoms into root _NET_SUPPORTED");
    }
}

- (void)createTimeMenu
{
    NSDebugLLog(@"gwcomp", @"MenuController: createTimeMenu - DISABLED (bundles only)");
    return;
    
    NSDebugLLog(@"gwcomp", @"MenuController: Creating time menu");
    
    NSDebugLLog(@"gwcomp", @"MenuController: Creating time formatters...");
    // Create formatters
    self.timeFormatter = [[NSDateFormatter alloc] init];
    NSDebugLLog(@"gwcomp", @"MenuController: Created timeFormatter");
    [self.timeFormatter setDateFormat:@"HH:mm"];
    NSDebugLLog(@"gwcomp", @"MenuController: Set time format");
    self.dateFormatter = [[NSDateFormatter alloc] init];
    NSDebugLLog(@"gwcomp", @"MenuController: Created dateFormatter");
    [self.dateFormatter setDateFormat:@"EEEE, MMMM d, yyyy"];
    NSDebugLLog(@"gwcomp", @"MenuController: Set date format");

    NSDebugLLog(@"gwcomp", @"MenuController: Creating menu and items...");
    // Create the menu and items
    self.timeMenu = [[NSMenu alloc] initWithTitle:@""];
    NSDebugLLog(@"gwcomp", @"MenuController: Created timeMenu");
    [self.timeMenu setAutoenablesItems:NO];
    NSDebugLLog(@"gwcomp", @"MenuController: Set autoenablesItems");
    self.timeMenuItem = [[NSMenuItem alloc] initWithTitle:@"00:00" action:nil keyEquivalent:@""];
    NSDebugLLog(@"gwcomp", @"MenuController: Created timeMenuItem");
    /*
    NSMenu *timeSubMenu = [[NSMenu alloc] initWithTitle:@"TimeSubMenu"];
    self.dateMenuItem = [[NSMenuItem alloc] initWithTitle:@"Loading..." action:nil keyEquivalent:@""];
    [self.dateMenuItem setEnabled:NO];
    [timeSubMenu addItem:self.dateMenuItem];
    [self.timeMenuItem setSubmenu:timeSubMenu];
    */
    [self.timeMenu addItem:self.timeMenuItem];
    
    // Create the menu view at the right edge
    CGFloat timeMenuWidth = 60;
    CGFloat timeMenuX = _barGeometry.contentSize.width - timeMenuWidth - 7;  // Move clock 7px left
    const CGFloat menuBarHeight = [[GSTheme theme] menuBarHeight];
    self.timeMenuView = [[TimeMenuView alloc] initWithFrame:NSMakeRect(timeMenuX, 0, timeMenuWidth, menuBarHeight)];
    [self.timeMenuView setMenu:self.timeMenu];
    [self.timeMenuView setHorizontal:YES];
    [self.timeMenuView setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin | NSViewMinYMargin];

    NSDebugLLog(@"gwcomp", @"MenuController: About to schedule time update timer");
    // Start timer to update time, also while a menu is open
    self.timeUpdateTimer = [NSTimer timerWithTimeInterval:1.0
                                                   target:self
                                                 selector:@selector(updateTimeMenu)
                                                 userInfo:nil
                                                  repeats:YES];
    MenuAddTimerToRunLoop(self.timeUpdateTimer, [NSRunLoop currentRunLoop]);
    NSDebugLLog(@"gwcomp", @"MenuController: Timer scheduled successfully");
    [self updateTimeMenu];
    NSDebugLLog(@"gwcomp", @"MenuController: Initial time update called");
}

- (void)updateTimeMenu
{
    NSDate *now = [NSDate date];
    NSString *timeString = [self.timeFormatter stringFromDate:now];
    [self.timeMenuItem setTitle:timeString];
    NSString *dateString = [self.dateFormatter stringFromDate:now];
    [self.dateMenuItem setTitle:dateString];
}

- (void)animateMenuSlideIn
{
    const CGFloat menuBarHeight = MenuControllerMenuBarHeight();
    
    // Start animation timer for smooth slide-in from above
    self.slideInStartTime = [NSDate timeIntervalSinceReferenceDate];
    self.slideInStartY = self.screenFrame.origin.y + self.screenSize.height + menuBarHeight;
    
    self.slideInAnimationTimer = [NSTimer scheduledTimerWithTimeInterval:0.016  // ~60fps
                                                                  target:self
                                                                selector:@selector(updateSlideInAnimation)
                                                                userInfo:nil
                                                                 repeats:YES];
    
    NSDebugLLog(@"gwcomp", @"MenuController: Menu slide-in animation started");
}

- (void)updateSlideInAnimation
{
    const CGFloat menuBarHeight = MenuControllerMenuBarHeight();
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - self.slideInStartTime;
    NSTimeInterval duration = 0.3;
    
    if (elapsed >= duration) {
        // Animation complete
        [self.slideInAnimationTimer invalidate];
        self.slideInAnimationTimer = nil;
        
        // Set final position (place menu bar at very top of the screen)
        [self.menuBar setFrameTopLeftPoint:NSMakePoint(self.screenFrame.origin.x,
                                                        self.screenFrame.origin.y + self.screenSize.height)];
        [self applyMenuBarDockAndStrutProperties];
        [self revealAppMenuWidget];
        NSDebugLLog(@"gwcomp", @"MenuController: Menu slide-in animation completed");

        /* The screen observer is registered only once the bar exists, so a
         * RandR change between reading the geometry and registering (the
         * window manager applies the saved layout at login while Menu is
         * still starting, late on a cold start) went unnoticed, and the bar
         * stayed laid out for the old screen: too short and away from the
         * top.  The server is asked again now. */
        NSRect primaryNow;
        MenuBarGeometry geometryNow = MenuControllerBarGeometry(&primaryNow);
        if (!NSEqualRects(primaryNow, self.screenFrame)
            || !NSEqualRects(geometryNow.windowFrame, _barGeometry.windowFrame)) {
            NSDebugLLog(@"gwcomp", @"MenuController: Screen changed while starting, laying the bar out again");
            [self screenParametersChanged:nil];
        }
    } else {
        // Interpolate from above the screen to the final position, in whole
        // pixels (see MenuBarSlideInTop)
        CGFloat currentY = MenuBarSlideInTop(self.slideInStartY - menuBarHeight,
                                             menuBarHeight, elapsed / duration);
        [self.menuBar setFrameTopLeftPoint:NSMakePoint(self.screenFrame.origin.x, currentY)];
    }
}

- (void)revealAppMenuWidget
{
    [self.appMenuWidget setHidden:NO];
    [self.appMenuWidget setNeedsDisplay:YES];
    NSDebugLLog(@"gwcomp", @"MenuController: AppMenuWidget revealed");
}

- (void)loadDesktopMenuIfAvailable
{
    NSDebugLLog(@"gwcomp", @"MenuController: Checking for Desktop/Workspace window to load default menu...");
    
    // Get all windows
    NSArray *windows = [MenuUtils getAllWindows];
    
    // Find the desktop window
    unsigned long desktopWindowId = 0;
    for (NSNumber *windowNum in windows) {
        unsigned long windowId = [windowNum unsignedLongValue];
        if ([MenuUtils isDesktopWindow:windowId]) {
            desktopWindowId = windowId;
            NSDebugLLog(@"gwcomp", @"MenuController: Found Desktop/Workspace window: 0x%lx", desktopWindowId);
            break;
        }
    }
    
    if (desktopWindowId == 0) {
        NSDebugLLog(@"gwcomp", @"MenuController: No Desktop/Workspace window found yet - will load when it appears");
        return;
    }
    
    // Check if this desktop window has a menu registered
    if ([[MenuProtocolManager sharedManager] hasMenuForWindow:desktopWindowId]) {
        NSDebugLLog(@"gwcomp", @"MenuController: Desktop/Workspace window has menu - loading it as default");
        // Load the desktop menu in the AppMenuWidget
        if (self.appMenuWidget) {
            [self.appMenuWidget displayMenuForWindow:desktopWindowId];
        }
    } else {
        NSDebugLLog(@"gwcomp", @"MenuController: Desktop/Workspace window found but no menu registered yet");
    }
}

@end
