/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * AppMenuWidget - Displays the active application's menu in the global
 * menu bar.  Optimized single-pass update path with coalescing.
 */

#import "AppMenuWidget.h"
#import "MenuQuitController.h"
#import "MenuApplicationActivation.h"
#import "MenuTransientOwner.h"
#import "MenuInstanceTakeover.h"
#import "RunningApplicationList.h"
#import "MenuQuitPolicy.h"
#import "MenuItemsFolder.h"
#import "MenuBarGeometry.h"
#import "MenuContentsMatch.h"
#import "MenuProtocolManager.h"
#import "WindowSwitchContext.h"
#import "MenuUtils.h"
#import "X11ShortcutManager.h"
#import "GTKActionHandler.h"
#import "DBusMenuActionHandler.h"
#import "DBusConnection.h"
#import "ActionSearch.h"
#import "SystemActions.h"
#import "ForceQuitPanel.h"
#import "AboutComputerPanel.h"
#import "MenuProfiler.h"
#import "MenuRunLoopModes.h"
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/Xatom.h>
#import <GNUstepGUI/GSTheme.h>
#import <dispatch/dispatch.h>

#if !defined(__linux__)
#import <sys/types.h>
#import <sys/sysctl.h>
#ifdef __FreeBSD__
#import <sys/user.h>
#endif
#endif

/* ── Tuning constants ────────────────────────────────────────────── */

/* Coalescing delay for window focus changes.  Multiple rapid notifications
   within this window are collapsed into a single update. */
#define COALESCE_DELAY_SECS     0.03

/* When a newly focused window has no menu registered yet, we retry up
   to MENU_RETRY_MAX times at MENU_RETRY_INTERVAL intervals.  Measured
   from the window coming to the front, idle and with every core busy:
   GTK, GNUstep and D-Bus menus come within 0.2 s, Qt's within 0.5 s (its
   module looks every 500 ms).  1.5 s leaves three times that; meanwhile
   the bar shows the program's name, and menus pushed later still come. */
#define MENU_RETRY_INTERVAL     0.1
#define MENU_RETRY_MAX          15       /* 15 x 0.1 = 1.5 seconds budget */

/* After a state pull/push, treat enabled/checkmark states as current for this
   long, so repeat menu opens skip the synchronous DO pull and stay lag-free. */
#define STATE_REFRESH_TTL       2.0

/* Minimum interval between system menu (⌘) app-list rebuilds. */
#define SYSTEM_MENU_CACHE_TTL   30.0

/* What an icon waiting in pendingIconItems is read from. */
typedef NS_ENUM(NSInteger, PendingIconKind) {
    /* An item of the Applications submenu: the workspace's icon. */
    PendingIconApplication,
    /* An item of the Menu Items folder: the workspace's icon. */
    PendingIconFile,
    /* A pref pane: its own image file. */
    PendingIconImageFile
};

/* Delay after the dropdown menu is dismissed before the modal power-action
   confirmation appears, so the dialog is not shown on top of the menu that
   is still closing. */
#define POWER_CONFIRM_DELAY_SECS  0.3

/* Startup desktop menu retry budget */
#define STARTUP_RETRY_INTERVAL  0.5
#define STARTUP_RETRY_MAX       15       /* 15 × 0.5 = 7.5 seconds budget */

NSString * const AppMenuWidgetDidRebuildMenuNotification = @"AppMenuWidgetDidRebuildMenuNotification";
NSString * const MenuShortcutDidChooseItemNotification = @"MenuShortcutDidChooseItemNotification";

/* ── AppMenuView (transparent NSMenuView subclass) ───────────────── */

/* The submenu of a folder in the Menu Items folder: which folder it shows
   and that folder's date when it was last read. */
@interface MenuItemsFolderMenu : NSMenu
@property (nonatomic, copy) NSString *folderPath;
@property (nonatomic, strong) NSDate *readDate;
@end

@implementation MenuItemsFolderMenu
@end

@interface AppMenuView : NSMenuView
@end

@implementation AppMenuView

/* Menu tracking looks the pointer up here, and the screen's top row of
   pixels lies just above the view (MenuBarPointOffTopEdge says why it
   counts as the bar). */
- (NSInteger)indexOfItemAtPoint:(NSPoint)point
{
    return [super indexOfItemAtPoint:MenuBarPointOffTopEdge(point, NSMaxY([self bounds]))];
}

- (NSView *)hitTest:(NSPoint)point
{
    return [super hitTest:MenuBarPointOffTopEdge(point, NSMaxY([self frame]))];
}

- (void)drawRect:(NSRect)dirtyRect
{
    [[NSColor clearColor] set];
    NSRectFill(dirtyRect);
    [super drawRect:dirtyRect];
}

- (BOOL)isOpaque
{
    return NO;
}

/* Override mouseUp: as a no-op to break the responder chain.  Without this,
 * [super mouseUp:theEvent] in NSView forwards the event up the responder
 * chain back to AppMenuWidget, causing infinite recursion. */
- (void)mouseUp:(NSEvent *)theEvent
{
    (void)theEvent;
}

@end

/* ── Private interface ───────────────────────────────────────────── */

@interface AppMenuWidget ()
{
    /* The full, unfolded top-level items of the menu currently displayed,
       in display order - captured fresh every time setupMenuViewWithMenu:
       builds a menu.  This is the source of truth setVisibleTopLevelItemCount:
       folds items out of and restores them into, so the result never
       depends on whatever fold happened to be applied before. */
    NSArray<NSMenuItem *> *_unfoldedTopLevelItems;

    /* Natural (unclipped) width of each entry in _unfoldedTopLevelItems,
       measured once right after the menu is built. */
    NSArray<NSNumber *> *_naturalTopLevelItemWidths;

    /* The single trailing ">>" item currently standing in for whatever
       titles are folded away, or nil when nothing is folded. */
    NSMenuItem *_overflowTitleItem;

    /* How many leading items of _unfoldedTopLevelItems are currently drawn
       directly (the rest, if any, live inside _overflowTitleItem's
       submenu).  Lets setVisibleTopLevelItemCount: no-op on a repeat call
       with the same count. */
    NSUInteger _currentVisibleTopLevelItemCount;
}

/* YES while the system (Command) menu or any of its submenus is being
   tracked/shown.  populateSystemMenu mutates self.systemMenu in place
   (removeItemAtIndex: + addItem:); doing that while the menu is tracked
   crashes GNUstep's NSMenuView in -itemAdded: because it posts
   NSMenuDidAddItemNotification to the very view that is tracking.  All
   structural repopulation must therefore be deferred to a non-tracking
   moment (setup, or mainMenuDidEndTracking:). */
@property (nonatomic, assign) BOOL menuTracking;

/* Menu items whose icons are still to be read: each entry holds the item,
   the path and its kind (PendingIconKind). */
@property (nonatomic, strong) NSMutableArray *pendingIconItems;

@property (nonatomic, strong, readwrite) NSMenu *currentMenu;

- (void)handleFocusChange:(WindowSwitchContext *)ctx;
- (void)coalesceTimerFired:(NSTimer *)timer;
- (void)menuRetryTimerFired:(NSTimer *)timer;
- (void)clearToSystemOnly;
- (BOOL)isShowingSystemOnlyMenu;
- (BOOL)showAddedMenuOnlyForWindow:(unsigned long)windowId;
- (void)displaySystemOnlyMenu;
- (BOOL)topLevelMenusMatch:(NSMenu *)a with:(NSMenu *)b;
- (unsigned long)readActiveWindowFromX11;
- (void)startupDesktopMenuLoad:(NSTimer *)timer;
- (void)closeOpenMenuTracking;
- (void)mainMenuDidEndTracking:(NSNotification *)note;
- (NSMenu *)reusableSystemMenu;
- (NSMenu *)buildCachedSystemMenu;

/* ── Application-level (windowless-app) menu support ──────────────── */
- (BOOL)displayApplicationMenuForPID:(pid_t)pid;
- (void)loadApplicationMenu:(NSMenu *)menu forPID:(pid_t)pid;
- (NSString *)applicationNameForPID:(pid_t)pid;

- (WindowSwitchContext *)contextForMenuOwnerOfDialog:(unsigned long)dialog pid:(pid_t)pid;
- (BOOL)windowRecentlyHadNoMenus:(unsigned long)windowId;

@end

/* ── Facts for the menu bar's state machine ──────────────────────── */

static MenuBarFocus *MenuBarFocusFromContext(WindowSwitchContext *ctx)
{
    if (ctx == nil) {
        return nil;
    }
    MenuBarFocus *focus = [[MenuBarFocus alloc] init];
    focus.window = ctx.windowId;
    focus.pid = ctx.pid;
    focus.applicationName = ctx.appName;
    focus.isDialog = ctx.isDialog;
    focus.isDesktop = ctx.isDesktop;
    focus.isMenuWindow = ctx.isSelfWindow;
    focus.hasRegisteredMenus = ctx.hasRegisteredMenu;
    return focus;
}

/* Answers the state machine's questions for one event.  The menus it
   fetches are kept, so the step that puts them up does not fetch them a
   second time (a D-Bus round trip for some programs). */
@interface AppMenuWidgetFacts : NSObject <MenuBarFacts>
- (instancetype)initWithWidget:(AppMenuWidget *)widget;
- (NSMenu *)menuOfWindow:(unsigned long)window;
@end

@implementation AppMenuWidgetFacts
{
    __weak AppMenuWidget *_widget;
    NSMutableDictionary *_menusByWindow;
}

- (instancetype)initWithWidget:(AppMenuWidget *)widget
{
    self = [super init];
    if (self) {
        _widget = widget;
        _menusByWindow = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSMenu *)menuOfWindow:(unsigned long)window
{
    NSNumber *key = [NSNumber numberWithUnsignedLong:window];
    id menu = [_menusByWindow objectForKey:key];
    if (menu == nil) {
        @try {
            menu = [_widget.protocolManager getMenuForWindow:window];
        } @catch (NSException *exception) {
            NSLog(@"AppMenuWidget: Exception getting menu for 0x%lx: %@", window, exception);
            menu = nil;
        }
        [_menusByWindow setObject:(menu ?: [NSNull null]) forKey:key];
    }
    return [menu isKindOfClass:[NSMenu class]] ? menu : nil;
}

- (pid_t)frontmostApplicationPID
{
    return [MenuUtils getActiveApplicationPID];
}

- (BOOL)canShowApplicationMenusOfPID:(pid_t)pid
{
    if (![_widget.protocolManager hasApplicationMenuForPID:pid]) {
        return NO;
    }
    NSMenu *menu = [_widget.protocolManager getApplicationMenuForPID:pid];
    return menu != nil && ![_widget isPlaceholderMenu:menu];
}

- (BOOL)applicationHasMenus:(pid_t)pid
{
    return [_widget.protocolManager hasApplicationMenuForPID:pid];
}

- (BOOL)windowHasMenus:(unsigned long)window
{
    return [_widget.protocolManager hasMenuForWindow:window];
}

- (BOOL)canShowMenusOfWindow:(unsigned long)window
{
    NSMenu *menu = [self menuOfWindow:window];
    return menu != nil && ![_widget isPlaceholderMenu:menu];
}

- (pid_t)ownerOfWindow:(unsigned long)window
{
    return [MenuUtils getWindowPID:window];
}

- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window
{
    NSMenu *shown = [_widget.menuView menu];
    NSMenu *candidate = [self menuOfWindow:window];
    return shown != nil && candidate != nil && [_widget topLevelMenusMatch:shown with:candidate];
}

- (BOOL)addsApplicationMenuForWindow:(unsigned long)window
{
    return window != 0
        && [[MenuQuitController sharedController] addsApplicationMenuForWindow:window];
}

- (MenuBarFocus *)focusOfMenuOwnerOfDialog:(MenuBarFocus *)dialog
{
    return MenuBarFocusFromContext([_widget contextForMenuOwnerOfDialog:dialog.window
                                                                    pid:dialog.pid]);
}

- (MenuBarFocus *)focusOfWindow:(unsigned long)window
{
    return MenuBarFocusFromContext([WindowSwitchContext contextForWindow:window
                                                         protocolManager:_widget.protocolManager]);
}

- (BOOL)windowRecentlyHadNoMenus:(unsigned long)window
{
    return [_widget windowRecentlyHadNoMenus:window];
}

- (unsigned long)activeWindowNow
{
    return [MenuUtils getActiveWindowFresh];
}

- (unsigned long)keyboardWindow
{
    Display *display = [MenuUtils sharedDisplay];
    if (display == NULL) {
        return 0;
    }
    Window focus = None;
    int revert = 0;
    XGetInputFocus(display, &focus, &revert);
    if (focus == None || focus == PointerRoot) {
        return 0;
    }
    return (unsigned long)focus;
}

@end

/* ── Implementation ──────────────────────────────────────────────── */

@implementation AppMenuWidget

#pragma mark - Lifecycle

- (id)initWithFrame:(NSRect)frameRect
{
    self = [super initWithFrame:frameRect];
    if (self) {
        _barState = MenuBarStateNothing();
        self.isInsideHandleFocusChange = NO;
        self.cachedAppBundleTreeTime = 0;
        self.windowsWithoutMenus = [NSMutableDictionary dictionary];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(shortcutDidChooseItem:)
                                                     name:MenuShortcutDidChooseItemNotification
                                                   object:nil];

        /* Defer initial system-only menu until the run loop is live. */
        [self performSelectorOnMainThread: @selector(setupInitialMenu)
                               withObject: nil waitUntilDone: NO];
    }
    return self;
}

/* The title of the top-level menu an item sits in, or nil for an item of
   the bar itself or one no longer in a menu. */
static NSString *MenuTopLevelTitleForItem(NSMenuItem *item)
{
    NSMenu *menu = [item menu];
    NSMenu *parent = [menu supermenu];
    if (menu == nil || parent == nil) {
        return nil;
    }
    while ([parent supermenu] != nil) {
        menu = parent;
        parent = [parent supermenu];
    }
    NSInteger index = [parent indexOfItemWithSubmenu:menu];
    return index >= 0 ? [[parent itemAtIndex:index] title] : nil;
}

- (void)shortcutDidChooseItem:(NSNotification *)note
{
    NSMenuItem *item = [note object];
    if (![item isKindOfClass:[NSMenuItem class]]) {
        return;
    }
    [self blinkTitle:MenuTopLevelTitleForItem(item) forPID:self.currentWindowPID];
}

- (void)blinkTitle:(NSString *)title forPID:(pid_t)pid
{
    NSMenuView *view = self.menuView;
    if ([title length] == 0 || pid == 0 || pid != self.currentWindowPID || view == nil) {
        return;
    }
    /* An open menu or a title already highlighted is the user's: leave it. */
    if ([self menuIsOpen] || [view highlightedItemIndex] >= 0) {
        return;
    }
    NSInteger index = [[view menu] indexOfItemWithTitle:title];
    if (index < 0) {
        return;
    }
    [view setHighlightedItemIndex:index];
    [[view window] display];
    [self performSelector:@selector(endTitleBlink:)
               withObject:[NSNumber numberWithInteger:index]
               afterDelay:0.15
                  inModes:MenuRunLoopModes()];
}

- (void)endTitleBlink:(NSNumber *)index
{
    NSMenuView *view = self.menuView;
    /* The user may have opened that menu meanwhile: then it stays highlighted. */
    if (view != nil && ![self menuIsOpen] && [view highlightedItemIndex] == [index integerValue]) {
        [view setHighlightedItemIndex:-1];
        [[view window] display];
    }
}

- (void)setupInitialMenu
{
    if (self.menuView) return;

    @try {
        [self displaySystemOnlyMenu];
    } @catch (NSException *exception) {
        NSLog(@"AppMenuWidget: Exception during initial menu setup: %@", exception);
    }

    /* Kick off startup desktop-menu detection. */
    [NSTimer scheduledTimerWithTimeInterval:0.3
                                     target:self
                                   selector:@selector(startupDesktopMenuLoad:)
                                   userInfo:@(0)
                                    repeats:NO];
}

- (void)startupDesktopMenuLoad:(NSTimer *)timer
{
    NSUInteger attempt = [timer.userInfo unsignedIntegerValue];
    unsigned long desktopWindowId = [MenuUtils findDesktopWindow];
    BOOL desktopHasMenus = desktopWindowId != 0
        && [self.protocolManager hasMenuForWindow:desktopWindowId];

    switch (MenuBarStartupStepFor(self.barState, attempt, STARTUP_RETRY_MAX,
                                  desktopWindowId, desktopHasMenus)) {
        case MenuBarStartupTryAgain:
            [NSTimer scheduledTimerWithTimeInterval:STARTUP_RETRY_INTERVAL
                                             target:self
                                           selector:@selector(startupDesktopMenuLoad:)
                                           userInfo:@(attempt + 1)
                                            repeats:NO];
            return;
        case MenuBarStartupStop:
            if (desktopHasMenus || attempt < STARTUP_RETRY_MAX) {
                NSLog(@"AppMenuWidget: Startup desktop-menu load cancelled - showing %@",
                      MenuBarStateDescription(self.barState));
            } else {
                NSLog(@"AppMenuWidget: Startup desktop-menu load: no Desktop menu after %lu attempts",
                      (unsigned long)STARTUP_RETRY_MAX);
            }
            return;
        case MenuBarStartupShowDesktop:
            break;
    }

    NSLog(@"AppMenuWidget: Startup desktop-menu load: showing Desktop menu for 0x%lx (attempt %lu)",
          desktopWindowId, (unsigned long)(attempt + 1));
    WindowSwitchContext *ctx = [WindowSwitchContext contextForWindow:desktopWindowId
                                                    protocolManager:self.protocolManager];
    if (ctx) {
        [self handleFocusChange:ctx];
    }
}

- (void)dealloc
{
    [self.coalesceTimer invalidate];
    [self.menuRetryTimer invalidate];
}

#pragma mark - State

- (unsigned long)currentWindowId
{
    return _barState.window;
}

- (pid_t)currentWindowPID
{
    return _barState.pid;
}

- (void)enterState:(MenuBarState)state
{
    if (!MenuBarStatesEqual(state, _barState)) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: %@ -> %@",
                    MenuBarStateDescription(_barState), MenuBarStateDescription(state));
    }
    _barState = state;
}

#pragma mark - Public API (called from MenuController and importers)

- (void)updateForActiveWindow
{
    unsigned long windowId = [self readActiveWindowFromX11];
    [self updateForActiveWindowId:windowId];
}

- (void)updateForActiveWindowId:(unsigned long)windowId
{

    if (!self.protocolManager) return;

    /* Cancel any existing coalesce timer; the new event supersedes it. */
    if (self.coalesceTimer) {
        [self.coalesceTimer invalidate];
        self.coalesceTimer = nil;
    }

    self.pendingCoalesceWindowId = windowId;

    /* Fire after COALESCE_DELAY_SECS so rapid-fire notifications collapse. */
    self.coalesceTimer = [NSTimer scheduledTimerWithTimeInterval:COALESCE_DELAY_SECS
                                                          target:self
                                                        selector:@selector(coalesceTimerFired:)
                                                        userInfo:nil
                                                         repeats:NO];
}

- (void)coalesceTimerFired:(NSTimer *)timer
{
    (void)timer;
    self.coalesceTimer = nil;

    unsigned long windowId = self.pendingCoalesceWindowId;

    if (windowId == 0) {
        AppMenuWidgetFacts *facts = [[AppMenuWidgetFacts alloc] initWithWidget:self];
        [self runPlan:MenuBarPlanForNoActiveWindow(self.barState, facts) facts:facts];
        return;
    }

    WindowSwitchContext *ctx = [WindowSwitchContext contextForWindow:windowId
                                                    protocolManager:self.protocolManager];
    if (!ctx) {
        [self clearToSystemOnly];
        return;
    }

    [self handleFocusChange:ctx];
}

- (void)checkAndDisplayMenuForNewlyRegisteredWindow:(unsigned long)windowId
{
    if (self.isInsideHandleFocusChange) return;
    self.isInsideHandleFocusChange = YES;
    @try {
        AppMenuWidgetFacts *facts = [[AppMenuWidgetFacts alloc] initWithWidget:self];
        [self runPlan:MenuBarPlanForRegisteredWindow(self.barState, self.menuAwait, windowId,
                                                     [self readActiveWindowFromX11], facts)
                facts:facts];
    } @finally {
        self.isInsideHandleFocusChange = NO;
    }
}

- (void)applicationMenusDidChangeForPID:(pid_t)pid
{
    AppMenuWidgetFacts *facts = [[AppMenuWidgetFacts alloc] initWithWidget:self];
    [self runPlan:MenuBarPlanForApplicationMenus(self.barState, pid, facts) facts:facts];
}

- (void)clearMenu
{
    self.currentApplicationName = nil;
    if (self.systemMenu) {
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSMenuDidBeginTrackingNotification
                                                      object:self.systemMenu];
        self.systemMenu = nil;
    }
    [self stopObservingBarMenu:self.currentMenu];
    self.currentMenu = nil;
    [self enterState:MenuBarStateNothing()];
    [self closeOpenMenuTracking];
    if (self.menuView) {
        [self.menuView setMenu:nil];
        [self.menuView setHidden:YES];
    }
    if (self.window) [self setNeedsDisplay:YES];
}

- (void)clearMenuAndHideView
{
    [self clearToSystemOnly];
}

- (void)displayMenuForWindow:(unsigned long)windowId
{
    WindowSwitchContext *ctx = [WindowSwitchContext contextForWindow:windowId
                                                    protocolManager:self.protocolManager];
    if (ctx) {
        /* Refresh hasRegisteredMenu since caller expects an immediate load attempt. */
        ctx.hasRegisteredMenu = [self.protocolManager hasMenuForWindow:windowId];
        [self handleFocusChange:ctx];
    }
}

#pragma mark - Core update path (single entry point)

/* The context of the window a dialog belongs to when that window has menus
   and the same program owns it, or nil. */
- (WindowSwitchContext *)contextForMenuOwnerOfDialog:(unsigned long)dialog pid:(pid_t)pid
{
    Display *display = [MenuUtils probeDisplay];
    if (!display) {
        return nil;
    }
    MenuProtocolManager *manager = self.protocolManager;
    unsigned long owner = MenuTransientOwnerWithMenu(dialog, 4,
        ^unsigned long (unsigned long window) {
            return MenuTransientOwnerOfWindow(display, window);
        },
        ^BOOL (unsigned long window) {
            return [manager hasMenuForWindow:window];
        });
    [MenuUtils releaseProbeDisplay:display];
    if (owner == 0) {
        return nil;
    }
    WindowSwitchContext *ownerCtx = [WindowSwitchContext contextForWindow:owner
                                                          protocolManager:manager];
    if (!ownerCtx || (pid != 0 && ownerCtx.pid != 0 && ownerCtx.pid != pid)) {
        return nil;
    }
    ownerCtx.hasRegisteredMenu = YES;
    return ownerCtx;
}

- (void)handleFocusChange:(WindowSwitchContext *)ctx
{
    if (!ctx || self.isInsideHandleFocusChange) return;
    self.isInsideHandleFocusChange = YES;
    @try {
        AppMenuWidgetFacts *facts = [[AppMenuWidgetFacts alloc] initWithWidget:self];
        [self runPlan:MenuBarPlanForFocus(self.barState, self.menuAwait,
                                          MenuBarFocusFromContext(ctx), facts)
                facts:facts];
    } @finally {
        self.isInsideHandleFocusChange = NO;
    }
}

/* Carries out the steps of a plan, in order. */
- (void)runPlan:(NSArray<MenuBarStep *> *)plan facts:(AppMenuWidgetFacts *)facts
{
    if ([plan count] > 0) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: %@: %@", MenuBarStateDescription(self.barState),
                    [plan componentsJoinedByString:@", "]);
    }
    for (MenuBarStep *step in plan) {
        switch (step.kind) {
            case MenuBarStepShowSystemMenuOnly:
                [self clearToSystemOnly];
                break;
            case MenuBarStepShowWindowMenus:
                [self showMenusOfWindow:step.window name:step.name facts:facts];
                break;
            case MenuBarStepShowAddedMenu:
                [self showAddedMenuOnlyForWindow:step.window];
                break;
            case MenuBarStepShowApplicationMenus:
                [self displayApplicationMenuForPID:step.pid];
                break;
            case MenuBarStepTakeQuitKeyWhileAwaiting:
                [[MenuQuitController sharedController] armForWindowAwaitingMenu:step.window];
                break;
            case MenuBarStepStartAwaiting:
                [self startAwaitingMenusOfWindow:step.window];
                break;
            case MenuBarStepContinueAwaiting:
                [self scheduleAwaitTick];
                break;
            case MenuBarStepStopAwaiting:
                [self cancelMenuRetry];
                break;
            case MenuBarStepRememberWindowWithoutMenus:
                [self rememberWindowWithoutMenus:step.window];
                break;
            case MenuBarStepReleaseQuitKey:
                [[MenuQuitController sharedController] forgetApplicationMenu];
                break;
            case MenuBarStepFollowWindow:
                [self updateForActiveWindowId:step.window];
                break;
        }
    }
}

- (void)showMenusOfWindow:(unsigned long)windowId name:(NSString *)name
                    facts:(AppMenuWidgetFacts *)facts
{
    NSMenu *menu = [facts menuOfWindow:windowId];
    if (menu == nil) {
        return;
    }
    [self loadMenu:menu forWindow:windowId];

    /* Pre-warm enabled/checkmark states on window switch so the user's first
       click on a title is already fresh and the tracking handler does not have
       to block on the synchronous DO pull.  Runs on the main queue after the
       current event so the switch itself is not delayed; the freshness gate in
       mainMenuDidBeginTracking: makes the click path lag-free. */
    if (![self.protocolManager menuStatesAreFreshForWindow:windowId
                                                withinTTL:STATE_REFRESH_TTL]) {
        [self performSelectorOnMainThread: @selector(refreshMenuStateOnMain:)
                               withObject: @(windowId) waitUntilDone: NO];
    }

    self.currentApplicationName = [name length] > 0 ? name : @"Unknown";
}

/* Deferred to the main run loop (performSelectorOnMainThread:).  Runs the
   synchronous DO state refresh after the current event so the window switch
   itself is not delayed; the freshness gate in mainMenuDidBeginTracking:
   makes the click path lag-free. */
- (void)refreshMenuStateOnMain:(NSNumber *)windowIdNum
{
    unsigned long windowId = [windowIdNum unsignedLongValue];
    [self.protocolManager refreshMenuStateForWindow:windowId];
}

#pragma mark - Awaiting menus

/* The bar of a program that has no menus of its own: the system menu and
   the application menu Menu adds, named after the program, with Quit.
   NO when Menu adds none for it (GNUstep programs, unnamed windows). */
- (BOOL)showAddedMenuOnlyForWindow:(unsigned long)windowId
{
    if (windowId == 0
        || ![[MenuQuitController sharedController] addsApplicationMenuForWindow:windowId]) {
        return NO;
    }
    if (self.barState.shows == MenuBarShowsAddedMenu && self.barState.window == windowId
        && self.menuView != nil && ![self.menuView isHidden]) {
        /* Shown already. */
        return YES;
    }
    NSLog(@"AppMenuWidget: Window 0x%lx has no menus; showing the application menu Menu adds", windowId);
    [self enterState:MenuBarStateAddedMenu(windowId, [MenuUtils getWindowPID:windowId])];
    [self setupMenuViewWithMenu:[[NSMenu alloc] initWithTitle:@""]];
    return YES;
}

- (void)startAwaitingMenusOfWindow:(unsigned long)windowId
{
    [self cancelMenuRetry];
    MenuBarAwait await = { windowId, 0 };
    self.menuAwait = await;
    [self scheduleAwaitTick];
    NSDebugLLog(@"gwcomp", @"AppMenuWidget: Awaiting the menus of 0x%lx", windowId);
}

- (void)scheduleAwaitTick
{
    [self.menuRetryTimer invalidate];
    self.menuRetryTimer = [NSTimer scheduledTimerWithTimeInterval:MENU_RETRY_INTERVAL
                                                           target:self
                                                         selector:@selector(menuRetryTimerFired:)
                                                         userInfo:nil
                                                          repeats:NO];
}

- (void)cancelMenuRetry
{
    if (self.menuRetryTimer) {
        [self.menuRetryTimer invalidate];
        self.menuRetryTimer = nil;
    }
    MenuBarAwait none = { 0, 0 };
    self.menuAwait = none;
}

- (void)menuRetryTimerFired:(NSTimer *)timer
{
    (void)timer;
    self.menuRetryTimer = nil;
    MenuBarAwait await = self.menuAwait;
    if (await.window == 0) {
        return;
    }
    await.attempts++;
    self.menuAwait = await;

    AppMenuWidgetFacts *facts = [[AppMenuWidgetFacts alloc] initWithWidget:self];
    NSArray<MenuBarStep *> *plan = MenuBarPlanForAwaitTick(self.barState, await,
                                                           [self readActiveWindowFromX11],
                                                           MENU_RETRY_MAX, facts);
    for (MenuBarStep *step in plan) {
        if (step.kind == MenuBarStepShowWindowMenus) {
            NSLog(@"AppMenuWidget: Menu appeared for 0x%lx on retry %lu", await.window,
                  (unsigned long)await.attempts);
        }
    }
    [self runPlan:plan facts:facts];
}

- (void)rememberWindowWithoutMenus:(unsigned long)windowId
{
    NSLog(@"AppMenuWidget: Window 0x%lx still has no menu after %d retries - caching as no-menu window",
          windowId, MENU_RETRY_MAX);
    /* Prune the cache before adding: entries for windows that never come
       back are only removed if that window is queried again, so without a
       cap the dictionary grows one entry per no-menu window forever. */
    if ([self.windowsWithoutMenus count] > 256) {
        NSDate *oldest = nil;
        NSNumber *oldestKey = nil;
        for (NSNumber *key in self.windowsWithoutMenus) {
            NSDate *stamp = [self.windowsWithoutMenus objectForKey:key];
            if (!oldest || [stamp compare:oldest] == NSOrderedAscending) {
                oldest = stamp;
                oldestKey = key;
            }
        }
        if (oldestKey) {
            [self.windowsWithoutMenus removeObjectForKey:oldestKey];
        }
    }
    [self.windowsWithoutMenus setObject:[NSDate date]
                                 forKey:[NSNumber numberWithUnsignedLong:windowId]];
}

/* Within 30 s of a wait that ended without menus a window is not waited for
   again; after that it may have got some. */
- (BOOL)windowRecentlyHadNoMenus:(unsigned long)windowId
{
    NSNumber *windowKey = [NSNumber numberWithUnsignedLong:windowId];
    NSDate *failTime = [self.windowsWithoutMenus objectForKey:windowKey];
    if (failTime == nil) {
        return NO;
    }
    if (-[failTime timeIntervalSinceNow] < 30.0) {
        return YES;
    }
    [self.windowsWithoutMenus removeObjectForKey:windowKey];
    return NO;
}

#pragma mark - Menu loading & display

- (BOOL)menuIsOpen
{
    for (NSWindow *win in [NSApp windows]) {
        if ([NSStringFromClass([win class]) hasPrefix:@"NSMenu"] && [win isVisible]) {
            return YES;
        }
    }
    return NO;
}

- (void)reloadMenuAfterAppChangeForWindow:(unsigned long)windowId
{
    if (windowId == 0 || windowId != self.currentWindowId) {
        return;
    }
    /* Rebuilding under an open menu would close it in the user's hands */
    if ([self menuIsOpen]) {
        [self performSelector:@selector(retryReloadAfterAppChange:)
                   withObject:[NSNumber numberWithUnsignedLong:windowId]
                   afterDelay:0.5];
        return;
    }
    NSMenu *fresh = [self.protocolManager getMenuForWindow:windowId];
    if (fresh == nil || windowId != self.currentWindowId) {
        return;
    }
    /* New ids alone need no rebuild: clicks look items up by title */
    if (MenuContentsMatch(self.currentMenu, fresh)) {
        return;
    }
    [self loadMenu:fresh forWindow:windowId evenIfUnchanged:YES];
}

- (void)showChangedMenuOfShownWindow:(NSMenu *)menu
{
    if (menu == nil || !MenuBarStateShowsWindow(self.barState)) {
        return;
    }
    [self loadMenu:menu forWindow:self.currentWindowId evenIfUnchanged:YES];
}

- (void)retryReloadAfterAppChange:(NSNumber *)windowKey
{
    [self reloadMenuAfterAppChangeForWindow:[windowKey unsignedLongValue]];
}

- (void)loadMenu:(NSMenu *)menu forWindow:(unsigned long)windowId
{
    [self loadMenu:menu forWindow:windowId evenIfUnchanged:NO];
}

/* evenIfUnchanged: a changed menu of the same window, whose top-level
   titles may be the same, is put up all the same. */
- (void)loadMenu:(NSMenu *)menu forWindow:(unsigned long)windowId
 evenIfUnchanged:(BOOL)evenIfUnchanged
{
    MENU_PROFILE_BEGIN(loadMenuForWindow);
    if (!menu) {
        MENU_PROFILE_END(loadMenuForWindow);
        return;
    }

    [self cancelMenuRetry];

    pid_t newPID = [MenuUtils getWindowPID:windowId];

    /* Skip rebuild when same window AND same PID - safe because only
       process restarts (which change PID) can leave stale DBus service
       names embedded in menu items.  Window-ID reuse across restarts
       is rare but would also be caught by the PID change. */
    if (!evenIfUnchanged &&
        newPID != 0 && self.currentWindowPID == newPID &&
        self.currentWindowId == windowId && self.currentMenu && self.menuView &&
        ![self.menuView isHidden] && [self.menuView menu] == self.currentMenu &&
        [self topLevelMenusMatch:self.currentMenu with:menu]) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Skipping menu rebuild for 0x%lx (same PID %d, unchanged)", windowId, newPID);
        MENU_PROFILE_END(loadMenuForWindow);
        return;
    }
    /* Same window, menu unchanged, but PID unknown (app does not set
       _NET_WM_PID).  Previously this fell through to a full rebuild on every
       focus notification, which over a long session repeatedly tore down and
       rebuilt the whole menu view tree and drained huge autorelease pools -
       Menu.app would burn CPU and stop responding.  Rebuild is only needed
       when the structure actually changed. */
    if (!evenIfUnchanged &&
        newPID == 0 && self.currentWindowId == windowId && self.currentMenu &&
        self.menuView && ![self.menuView isHidden] &&
        [self.menuView menu] == self.currentMenu &&
        [self topLevelMenusMatch:self.currentMenu with:menu]) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Skipping menu rebuild for 0x%lx (same window, unchanged, PID unknown)", windowId);
        MENU_PROFILE_END(loadMenuForWindow);
        return;
    }

    unsigned long previousWindowId = self.currentWindowId;
    pid_t previousPID = self.currentWindowPID;
    [self enterState:MenuBarStateWindowMenus(windowId, newPID)];

    /* Clear shortcuts only on cross-app switch.
     
       Primary heuristic: PID comparison.  When both the previous and the new
       window have a valid PID and they differ, we are clearly switching apps.
     
       Fallback (window-ID change + unknown PID): many GNUstep applications do
       not set _NET_WM_PID on their X11 windows, causing getWindowPID: to
       return 0.  In that case the primary heuristic cannot fire, and the old
       application's shortcuts (e.g. Chrome's Cmd+W) stay registered in X11
       even after the user has switched to a different process.  To catch this,
       we also clean up when the window ID has changed AND the new PID is 0
       (unknown).  This is safe because the same-app-same-PID case still works:
       when two windows of the same app have valid PIDs, the primary heuristic
       correctly returns NO and we keep the shortcuts. */
    BOOL switchingApp = (previousPID != 0 && self.currentWindowPID != 0 && previousPID != self.currentWindowPID);
    if (!switchingApp && self.currentWindowPID == 0 && previousWindowId != 0 && previousWindowId != windowId) {
        switchingApp = YES;
    }
    /* Leaving an application menu (shown while the app had no window): its
       shortcuts were taken by Menu because the app had no keyboard; now one
       of its windows has it and handles them itself. */
    if (!switchingApp && previousWindowId == 0 && previousPID != 0) {
        switchingApp = YES;
    }
    if (switchingApp) {
        [[X11ShortcutManager sharedManager] unregisterNonDirectShortcuts];
    }

    @try {
        [self setupMenuViewWithMenu:menu];
    } @catch (NSException *exception) {
        NSLog(@"AppMenuWidget: Exception in setupMenuViewWithMenu: %@", exception);
        [self clearToSystemOnly];
        MENU_PROFILE_END(loadMenuForWindow);
        return;
    }

    /* Re-register shortcuts for this menu. */
    [self reregisterShortcutsForMenu:menu windowId:windowId];
    MENU_PROFILE_END(loadMenuForWindow);
}

#pragma mark - Application-level menu display (windowless apps)

/* Show the application-level menu of the given PID.  Returns NO when there is
   no such menu, so callers can fall through to their normal handling. */
- (BOOL)displayApplicationMenuForPID:(pid_t)pid
{
    if (pid <= 0) return NO;
    NSMenu *menu = [self.protocolManager getApplicationMenuForPID:pid];
    if (!menu || [self isPlaceholderMenu:menu]) return NO;
    [self loadApplicationMenu:menu forPID:pid];
    return YES;
}

/* Display the application-level menu of a windowless app.  Mirrors
   loadMenu:forWindow: but keys everything off the PID and uses window id 0 so
   the menu actions resolve through the GNUstep clientName path. */
- (void)loadApplicationMenu:(NSMenu *)menu forPID:(pid_t)pid
{
    MENU_PROFILE_BEGIN(loadApplicationMenuForPID);
    if (!menu || pid <= 0) {
        MENU_PROFILE_END(loadApplicationMenuForPID);
        return;
    }

    [self cancelMenuRetry];

    /* Skip rebuild when we are already showing this app's menu with the same
       structure - repeated FocusIn events for the same windowless app (e.g.
       after its window closed) must not tear down and rebuild the view tree
       on every event. */
    if (self.currentWindowId == 0 && self.currentWindowPID == pid &&
        self.currentMenu && self.menuView && ![self.menuView isHidden] &&
        [self.menuView menu] == self.currentMenu &&
        [self topLevelMenusMatch:self.currentMenu with:menu]) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Skipping app-menu rebuild for PID %d (unchanged)", (int)pid);
        MENU_PROFILE_END(loadApplicationMenuForPID);
        return;
    }

    pid_t previousPID = self.currentWindowPID;
    [self enterState:MenuBarStateApplicationMenus(pid)];
    self.currentApplicationName = [self applicationNameForPID:pid];

    if (previousPID != 0 && previousPID != pid) {
        [[X11ShortcutManager sharedManager] unregisterNonDirectShortcuts];
    }

    @try {
        [self setupMenuViewWithMenu:menu];
    } @catch (NSException *exception) {
        NSLog(@"AppMenuWidget: Exception in loadApplicationMenu: %@", exception);
        [self clearToSystemOnly];
        MENU_PROFILE_END(loadApplicationMenuForPID);
        return;
    }

    /* Re-register shortcuts for this menu under window id 0 (the app-level
       pseudo-window).  The GNUstep handler is the only one that can provide
       an app-level menu, and it does not grab X11 shortcuts, so this is a
       no-op for the shortcut manager. */
    [self reregisterShortcutsForMenu:menu windowId:0];
    MENU_PROFILE_END(loadApplicationMenuForPID);
}

/* Best-effort display name for the app behind the given PID.  GNUstep's
   NSWorkspace connects to the Workspace app over Distributed Objects and
   -launchedApplications through that proxy can crash or return non-dictionary
   elements, so read the process name straight from the OS instead. */
- (NSString *)applicationNameForPID:(pid_t)pid
{
    if (pid <= 0) return @"Unknown";

#ifdef __linux__
    char procPath[64];
    snprintf(procPath, sizeof(procPath), "/proc/%d/comm", (int)pid);
    FILE *fp = fopen(procPath, "r");
    if (fp) {
        char comm[256] = {0};
        if (fgets(comm, sizeof(comm), fp)) {
            fclose(fp);
            char *nl = strchr(comm, '\n');
            if (nl) *nl = '\0';
            if (strlen(comm) > 0) return [NSString stringWithUTF8String:comm];
        } else {
            fclose(fp);
        }
    }
    return @"Unknown";
#else
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)pid };
    struct kinfo_proc kp;
    size_t len = sizeof(kp);
    if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && len > 0) {
#ifdef __FreeBSD__
        const char *name = kp.ki_comm;
#else
        const char *name = kp.p_comm;
#endif
        if (name && strlen(name) > 0) {
            return [NSString stringWithCString:name encoding:NSUTF8StringEncoding];
        }
    }
    return @"Unknown";
#endif
}

/* Close any open dropdown menu (attached submenu panel) attached to the
   current menu view, and clear the highlighted item.

   GNUstep's NSMenuView embeds each open dropdown submenu as an "attached"
   NSMenuPanel that is created and torn down while its tracking loop runs.  If
   the menu view is destroyed or its menu replaced while such a panel is open,
   the panel is orphaned - it stays in the window list, is never unmapped, and
   keeps consuming pointer input (the "wedged" menu bar that no longer reacts
   to clicks).  This routine walks the attached-menu chain and detaches/clears
   it, so a menu-view rebuild always starts from a clean, non-tracking state.

   It only acts on the transient panels opened by the menu bar - it does not
   and cannot affect the normal application windows. */
- (void)closeOpenMenuTracking
{
    if (!self.menuView) return;

    NSView *view = self.menuView;
    if (![view isKindOfClass:[NSMenuView class]]) return;
    NSMenuView *menuView = (NSMenuView *)view;

    @try {
        /* Close the first-level dropdown (its NSMenuPanel window) by ordering
           the panel out, and clear the highlighted item.

           The attached menu must NOT be messaged directly: when a dropdown
           has been wedged (the menu view torn down while its panel was still
           open), menuView.attachedMenu still points at an NSMenu that has
           already been released, and sending it a message segfaults.  Menu
           windows are retained by NSApp, so closing them by window is always
           safe; ordering them out is exactly what un-wedges the menu bar
           (an orphaned, still-mapped panel is what swallowed pointer input).
           This app owns only its menu-bar dropdowns and the search results
           menu as NSMenuPanels, so closing all visible ones matches the
           original intent of tearing down any open menu tracking. */
        NSArray *windows = [[NSApp windows] copy];
        for (NSWindow *win in windows) {
            NSString *cls = NSStringFromClass([win class]);
            if ([cls hasPrefix:@"NSMenu"] && [win isVisible]) {
                [win orderOut:nil];
            }
        }

        [menuView setHighlightedItemIndex:-1];
    } @catch (NSException *e) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: closeOpenMenuTracking: %@", e);
    }
}

/* The system ⌘ submenu is structurally identical on every menu-bar rebuild
   (Search, System Preferences + prefs-panes, power actions, and the dynamic
   Applications list).  Build it once and reuse it: rebuilding it per switch
   made every switch tear down and rebuild the same large tree, and releasing
   the old tree was a multi-second 100%-CPU dealloc cascade through
   NSMenu/NSMenuView/NSWindow (exacerbated by GNUstep's per-object
   NSNotificationCenter observer sweeps and autorelease churn).  The widget's
   tracking observer and delegate are (re)registered by the caller. */
- (NSMenu *)reusableSystemMenu
{
    if (!self.cachedSystemMenu) {
        /* Build the system menu once and cache it. */
        [self buildCachedSystemMenu];
    } else {
        /* Each bar rebuild creates a fresh AppMenuView, but the cached system
           menu keeps the NSMenuView representation from a previous bar
           generation.  That stale representation carries a stale frame, which
           makes GNUstep misposition the Applications launcher (and other
           submenus) far from the dropdown.  Replace the representation with a
           fresh one so GNUstep recomputes submenu geometry in the current
           window context.  Cheap: a bare NSMenuView has no submenu views, so
           no teardown cascade runs here. */
        NSMenuView *freshRep = [[NSMenuView alloc] initWithFrame:NSZeroRect];
        [self.cachedSystemMenu setMenuRepresentation:freshRep];
    }
    return self.cachedSystemMenu;
}

/* Build the system ⌘ submenu.  Called once from reusableSystemMenu. */
- (NSMenu *)buildCachedSystemMenu
{
    NSMenu *sysMenu = [[NSMenu alloc] initWithTitle:@"System"];

    NSMenuItem *searchItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Search...", nil)
                                                        action:@selector(toggleSearch:)
                                                 keyEquivalent:@" "];
    [searchItem setKeyEquivalentModifierMask:NSCommandKeyMask];
    [searchItem setTarget:[ActionSearchController sharedController]];
    [sysMenu addItem:searchItem];
    [sysMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *aboutItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"About This Computer", nil)
                                                       action:@selector(showPanel:)
                                                keyEquivalent:@""];
    [aboutItem setTarget:[AboutComputerPanelController sharedController]];
    [sysMenu addItem:aboutItem];
    [sysMenu addItem:[NSMenuItem separatorItem]];

    NSMenu *prefsSubmenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"System Preferences", nil)];
    self.systemPrefsSubmenu = prefsSubmenu;
    self.systemPrefsSubmenuPopulated = NO;
    /* Populate eagerly so the submenu is never empty: GNUstep's
       auto-enabling greys out an item whose submenu has no items, which
       would make "System Preferences" unclickable. */
    [self populatePrefPanesSubmenu];
    NSMenuItem *prefsItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"System Preferences", nil)
                                                       action:@selector(openSystemPreferences:)
                                                keyEquivalent:@""];
    [prefsItem setTarget:self];
    [sysMenu addItem:prefsItem];
    [prefsItem setSubmenu:prefsSubmenu];
    [sysMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *forceQuitItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Force Quit...", nil)
                                                           action:@selector(showForceQuitPanel:)
                                                    keyEquivalent:@"\033"];
    [forceQuitItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
    [forceQuitItem setTarget:self];
    [sysMenu addItem:forceQuitItem];
    [sysMenu addItem:[NSMenuItem separatorItem]];

    /* Power actions: shut down, restart and log out, ported from the
     * Workspace main menu into the Command menu. */
    if ([SystemActions canSleep]) {
        /* No confirmation: sleeping loses nothing. */
        NSMenuItem *sleepItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Sleep", nil)
                                                           action:@selector(sleepSystem:)
                                                    keyEquivalent:@""];
        [sleepItem setTarget:self];
        [sysMenu addItem:sleepItem];
    }

    NSMenuItem *restartItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Restart...", nil)
                                                         action:@selector(restart:)
                                                  keyEquivalent:@""];
    [restartItem setTarget:self];
    [sysMenu addItem:restartItem];

    NSMenuItem *shutDownItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Shut Down...", nil)
                                                          action:@selector(shutDown:)
                                                   keyEquivalent:@""];
    [shutDownItem setTarget:self];
    [sysMenu addItem:shutDownItem];

    NSMenuItem *logOutItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Log Out...", nil)
                                                        action:@selector(logOut:)
                                                 keyEquivalent:@""];
    [logOutItem setTarget:self];
    [sysMenu addItem:logOutItem];

    self.systemMenuPopulatedFromCache = NO;
    [sysMenu setDelegate:self];
    [[ActionSearchController sharedController] setAppMenuWidget:self];

    self.cachedSystemMenu = sysMenu;
    /* Built once, when Menu starts: the folder is made then, if it can be,
       so the user finds where to put things. */
    MenuItemsFolderCreateIfPossible(MenuItemsFolderPath());
    [self showMenuItemsFolder];
    return sysMenu;
}

/* The tracking notifications of a menu the bar no longer shows.  Left
   registered, every menu ever shown would stay in the notification
   center's tables, and each removal of an observer walks them all. */
- (void)stopObservingBarMenu:(NSMenu *)menu
{
    if (menu == nil) {
        return;
    }
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver:self name:NSMenuDidBeginTrackingNotification object:menu];
    [center removeObserver:self name:NSMenuDidEndTrackingNotification object:menu];
}

- (void)setupMenuViewWithMenu:(NSMenu *)menu
{
    MENU_PROFILE_BEGIN(setupMenuViewWithMenu);
    if (!menu) {
        MENU_PROFILE_END(setupMenuViewWithMenu);
        return;
    }

    /* Close any open dropdown submenu BEFORE destroying the menu view.
       A dropdown (NSMenuPanel) is an attached submenu created by GNUstep's
       NSMenuView tracking loop.  If we tear the menu view down while one is
       open, detachSubmenu never runs, the panel is orphaned but stays in the
       window list and keeps swallowing pointer input - the menu bar goes
       "wedged" and stops responding to clicks.  Force the detach up front so
       a rebuild can never orphan an open panel. */
    [self closeOpenMenuTracking];

    if (self.currentMenu != menu) {
        [self stopObservingBarMenu:self.currentMenu];
    }
    self.currentMenu = menu;

    NSWindow *window = [self window];
    if (window) [window disableFlushWindow];

    @try {
        /* Tear down old menu view.  A fresh AppMenuView is required per switch:
           GNUstep's -[NSMenuView setMenu:] only appends item cells and never
           clears them (NSMenuView.m:273-325, :250), and a kept/reused view would
           keep observing its menu - the importer replaces/rebuilds a window's
           menu item array, leaving the view's _items_link dangling and crashing
           in -itemAdded: (NSMenuView.m:507).  setMenu:nil on teardown nils
           _items_link and removes the observers, which is what makes this safe. */
        /* No removeObserver: of the view itself: without a name GNUstep
           walks every observation there is, and NSMenuView's dealloc does
           that walk anyway. */
        if (self.menuView) {
            [self.menuView setMenu:nil];
            [self.menuView removeFromSuperview];
            self.menuView = nil;
        }

        /* Remove any pre-existing ⌘ items so we don't duplicate. */
        NSMutableIndexSet *commandIndexes = [NSMutableIndexSet indexSet];
        NSArray *menuItems = [menu itemArray];
        for (NSUInteger i = 0; i < [menuItems count]; i++) {
            NSMenuItem *existing = [menuItems objectAtIndex:i];
            /* The ⌘ item and the application menu with Quit are Menu's own
               and are put in again below. */
            if ([[existing title] isEqualToString:@"⌘"]
                || [[existing representedObject] isEqual:MenuQuitAddedMenuMarker]) {
                [commandIndexes addIndex:i];
            }
        }
        [commandIndexes enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger idx, BOOL *stop) {
            (void)stop;
            [menu removeItemAtIndex:idx];
        }];

        /* Build the system ⌘ submenu once and reuse it across every rebuild.
           Recreating it per switch made each switch tear down and rebuild the
           same ~40-menu tree (System Preferences prefs-panes plus the dynamic
           Applications list); releasing the old tree was a multi-second
           100%-CPU dealloc cascade through NSMenu/NSMenuView/NSWindow. */
        NSMenu *sysMenu = [self reusableSystemMenu];
        /* The cached system menu may still be attached as the submenu of a
           ⌘ item from a previous bar generation (that menu's ⌘ item is
           removed from its menu but GNUstep keeps the item's submenu
           relationship alive).  Re-attaching an attached menu raises
           NSInvalidArgumentException ("submenu already has supermenu"),
           which makes the whole load fail and the bar fall back to
           system-only.  Detach the cached menu first. */
        if ([sysMenu supermenu] != nil) {
            [sysMenu setSupermenu:nil];
        }
        self.systemMenu = sysMenu;

        /* Populate the Applications launcher (and scan the app tree) once,
           while the menu is NOT being tracked.  Doing this during tracking -
           as systemMenuDidBeginTracking: / menuNeedsUpdate: used to - crashes
           GNUstep's NSMenuView (see menuTracking above).  On later switches
           populateSystemMenu early-returns on its cache, so this stays cheap. */
        /* The Applications list is a convenience: when building it fails the
           command menu must still be on the bar, or no menu at all would be
           left to reach System Preferences, Log Out or Shut Down. */
        @try {
            [self populateSystemMenu];
        } @catch (NSException *exception) {
            NSLog(@"AppMenuWidget: System menu not fully populated: %@", exception);
        }

        /* Keep the widget observing the cached menu's tracking notification
           exactly once (remove-then-add is idempotent). */
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSMenuDidBeginTrackingNotification
                                                      object:sysMenu];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(systemMenuDidBeginTracking:)
                                                     name:NSMenuDidBeginTrackingNotification
                                                   object:sysMenu];

        NSMenuItem *sysItem = [[NSMenuItem alloc] initWithTitle:@"⌘" action:nil keyEquivalent:@""];
        [sysItem setSubmenu:sysMenu];
        [menu insertItem:sysItem atIndex:0];

        /* A program whose menus have no Quit (Chromium's) gets an
           application menu named after it with one; terminals and Emacs
           keep Command-Q (Alt-Q) for themselves. */
        NSMenuItem *quitMenuItem = nil;
        @try {
            quitMenuItem = [[MenuQuitController sharedController]
                applicationMenuItemForWindow:self.currentWindowId menu:menu];
        } @catch (NSException *exception) {
            NSLog(@"AppMenuWidget: No Quit menu added: %@", exception);
        }
        if (quitMenuItem != nil) {
            [menu insertItem:quitMenuItem atIndex:1];
        }

        /* Create a fresh menu view for this switch (see the teardown comment
           above for why reuse is unsafe with GNUstep's NSMenuView). */
        NSRect mvFrame = NSMakeRect(0, 0, [self bounds].size.width, [self bounds].size.height);
        AppMenuView *view = [[AppMenuView alloc] initWithFrame:mvFrame];
        [view setHorizontal:YES];
        [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [view setMenu:menu];
        [view setHidden:NO];
        [self addSubview:view];
        self.menuView = view;

        [menu setDelegate:self];
        /* GNUstep's NSMenuView posts NSMenuDidBeginTrackingNotification only
           for the top-level trackWithEvent: call (the main menu bar view).
           Submenu views use _trackWithEvent: which does NOT post notifications.
           Therefore we observe the notification on the main menu itself, and
           call refreshMenuStateForWindow: whenever the user begins interacting
           with the menu bar.  This ensures enabled/disabled states (e.g. Copy
           after Select All) are pulled from the app before the user opens any
           submenu. */
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSMenuDidBeginTrackingNotification
                                                      object:menu];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(mainMenuDidBeginTracking:)
                                                     name:NSMenuDidBeginTrackingNotification
                                                   object:menu];

        /* Observe the end of tracking too.  GNUstep only closes a menu bar's
           first-level dropdown panel itself when the interface style is
           Windows95 (NSMenuView.m line 1919 guards on mainWindowMenuView being
           non-nil, which is only set for that style).  With any other style the
           dropdown window stays mapped after every interaction, sitting over
           the menu bar and swallowing clicks - the "wedged" menu.  Close it
           right after tracking ends so it can never stick. */
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSMenuDidEndTrackingNotification
                                                      object:menu];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(mainMenuDidEndTracking:)
                                                     name:NSMenuDidEndTrackingNotification
                                                   object:menu];


        /* Wire up items without a target. */
        BOOL isGNUStepMenu = NO;
        NSArray *items = [menu itemArray];
        for (NSMenuItem *item in items) {
            if ([item hasSubmenu]) {
                for (NSMenuItem *sub in [[item submenu] itemArray]) {
                    NSDictionary *rep = [sub representedObject];
                    if ([rep isKindOfClass:[NSDictionary class]] &&
                        [rep objectForKey:@"clientName"] && [rep objectForKey:@"windowId"]) {
                        isGNUStepMenu = YES;
                        break;
                    }
                }
                if (isGNUStepMenu) break;
            }
        }
        if (!isGNUStepMenu) {
            for (NSMenuItem *item in items) {
                if (![item hasSubmenu] && ![item target]) {
                    [item setTarget:self];
                    [item setAction:@selector(menuItemClicked:)];
                }
            }
        }

        /* Capture the freshly-built, still-unfolded top level (this window's
           menu changed, so the widths the menu bar's layout decision was
           based on are now stale) and measure each item's natural width
           before anything ever folds it away. */
        _unfoldedTopLevelItems = [items copy];
        _overflowTitleItem = nil;
        _currentVisibleTopLevelItemCount = [_unfoldedTopLevelItems count];
        [view sizeToFit];
        NSMutableArray *widths = [NSMutableArray arrayWithCapacity:[_unfoldedTopLevelItems count]];
        for (NSUInteger i = 0; i < [_unfoldedTopLevelItems count]; i++) {
            NSRect r = [view rectOfItemAtIndex:i];
            [widths addObject:@(NSWidth(r))];
        }
        _naturalTopLevelItemWidths = [widths copy];

        [self setNeedsDisplay:YES];

        /* Let the menu bar's layout re-decide how many titles/extras fit
           now that the title widths may have changed (a different active
           window can have a wildly different number/length of menus). */
        [[NSNotificationCenter defaultCenter] postNotificationName:AppMenuWidgetDidRebuildMenuNotification
                                                            object:self];

        /* Diagnostic log - gated so the string building itself (a walk of all
           top-level item titles on EVERY menu-bar rebuild) only happens when
           debug logging is enabled. */
        static BOOL menuBarDiagEnabled = NO;
        static dispatch_once_t diagOnce;
        dispatch_once(&diagOnce, ^{
            menuBarDiagEnabled = (getenv("GDEBUG") != NULL);
        });
        if (menuBarDiagEnabled) {
            NSMutableString *desc = [NSMutableString stringWithFormat:@"[MENUBAR win=0x%lx app=%@] ",
                                     self.currentWindowId, self.currentApplicationName ?: @"nil"];
            for (NSUInteger i = 0; i < [items count]; i++) {
                if (i > 0) [desc appendString:@" | "];
                NSMenuItem *it = [items objectAtIndex:i];
                [desc appendFormat:@"'%@'%@", [it title], [it hasSubmenu] ? @"\u25b6" : @""];
            }
            NSLog(@"%@", desc);
        }
    } @finally {
        if (window) {
            [window enableFlushWindow];
            [window flushWindow];
            [[window contentView] setNeedsDisplay:YES];
        }
        MENU_PROFILE_END(setupMenuViewWithMenu);
    }
}

#pragma mark - Menu bar layout (title overflow)

- (NSArray<NSNumber *> *)topLevelItemWidths
{
    return _naturalTopLevelItemWidths ?: @[];
}

- (void)setVisibleTopLevelItemCount:(NSUInteger)count
{
    NSUInteger total = [_unfoldedTopLevelItems count];
    if (total == 0) return;
    if (count > total) count = total;
    if (count == _currentVisibleTopLevelItemCount) return;

    NSMenu *menu = self.currentMenu;
    if (!menu) return;

    /* Rebuild the top level from the cached, unfolded list every time
       rather than patching whatever fold is currently applied - the result
       then never depends on the previous state.  The moved items keep
       their own submenu/target/action; only which slot they occupy
       changes. */
    if (_overflowTitleItem) {
        [_overflowTitleItem setSubmenu:nil];
        _overflowTitleItem = nil;
    }
    while ([menu numberOfItems] > 0) {
        [menu removeItemAtIndex:0];
    }

    for (NSUInteger i = 0; i < count; i++) {
        [menu addItem:_unfoldedTopLevelItems[i]];
    }
    if (count < total) {
        /* ">>" is the conventional stand-in for menu titles that do not
           fit, understood without reading any language - it must never be
           what gives way, since it is what keeps the app's own titles from
           being silently clipped when nothing else is left to collapse. */
        NSMenu *overflowMenu = [[NSMenu alloc] initWithTitle:@">>"];
        [overflowMenu setAutoenablesItems:NO];
        for (NSUInteger i = count; i < total; i++) {
            [overflowMenu addItem:_unfoldedTopLevelItems[i]];
        }
        NSMenuItem *overflow = [[NSMenuItem alloc] initWithTitle:@">>" action:NULL keyEquivalent:@""];
        [overflow setSubmenu:overflowMenu];
        [menu addItem:overflow];
        _overflowTitleItem = overflow;
    }

    _currentVisibleTopLevelItemCount = count;
    [self.menuView sizeToFit];
    [self setNeedsDisplay:YES];
}

#pragma mark - Menu comparison (lightweight, top-level only)

- (BOOL)topLevelMenusMatch:(NSMenu *)a with:(NSMenu *)b
{
    if (!a || !b) return NO;

    NSArray *itemsA = [a itemArray];
    NSArray *itemsB = [b itemArray];

    /* Filter out the synthetic ⌘ item for comparison. */
    NSMutableArray *filteredA = [NSMutableArray arrayWithCapacity:[itemsA count]];
    NSMutableArray *filteredB = [NSMutableArray arrayWithCapacity:[itemsB count]];
    for (NSMenuItem *it in itemsA) {
        if (![[it title] isEqualToString:@"⌘"]
            && ![[it representedObject] isEqual:MenuQuitAddedMenuMarker]) [filteredA addObject:it];
    }
    for (NSMenuItem *it in itemsB) {
        if (![[it title] isEqualToString:@"⌘"]
            && ![[it representedObject] isEqual:MenuQuitAddedMenuMarker]) [filteredB addObject:it];
    }

    if ([filteredA count] != [filteredB count]) return NO;

    for (NSUInteger i = 0; i < [filteredA count]; i++) {
        NSMenuItem *ia = [filteredA objectAtIndex:i];
        NSMenuItem *ib = [filteredB objectAtIndex:i];
        if (![[ia title] isEqualToString:[ib title]]) return NO;
        if ([ia isEnabled] != [ib isEnabled]) return NO;
        if ([ia hasSubmenu] != [ib hasSubmenu]) return NO;
    }
    return YES;
}

#pragma mark - System-only menu state

- (void)clearToSystemOnly
{
    /* Don't clear while the search panel is visible - it needs the
       current app menu items to search through. */
    if ([[ActionSearchController sharedController] isSearchVisible]) {
        return;
    }

    // CRITICAL: Always unregister non-direct (app-registered) shortcuts when the menu is
    // cleared to system-only state.  Without this, shortcuts from a previously-focused
    // application (e.g. Chrome's Cmd+W) remain live in X11 after the user has switched to
    // a process that doesn't trigger the loadMenu:forWindow: cleanup path (e.g. when the
    // new window has no registered menu, or when the retry budget is exhausted).
    [[X11ShortcutManager sharedManager] unregisterNonDirectShortcuts];
    [[MenuQuitController sharedController] forgetApplicationMenu];

    [self cancelMenuRetry];

    if ([self isShowingSystemOnlyMenu] && self.menuView && ![self.menuView isHidden]) {
        return;
    }

    [self clearMenu];
    [self displaySystemOnlyMenu];
}

- (void)displaySystemOnlyMenu
{
    if ([self isShowingSystemOnlyMenu] && self.menuView && ![self.menuView isHidden]) return;
    [self enterState:MenuBarStateSystemMenuOnly()];
    NSMenu *empty = [[NSMenu alloc] initWithTitle:@""];
    [self setupMenuViewWithMenu:empty];
}

- (BOOL)isShowingSystemOnlyMenu
{
    return self.barState.shows == MenuBarShowsSystemMenuOnly && self.currentMenu != nil;
}

- (BOOL)isPlaceholderMenu:(NSMenu *)menu
{
    if (!menu || [[menu itemArray] count] == 0) return YES;
    NSArray *items = [menu itemArray];
    if ([items count] == 1 && [[[items objectAtIndex:0] title] isEqualToString:@"GTK Application"]) return YES;
    return NO;
}

#pragma mark - X11 helpers

- (unsigned long)readActiveWindowFromX11
{
    Display *display = [MenuUtils sharedDisplay];
    if (!display) return 0;

    Window root = DefaultRootWindow(display);
    Window activeWindow = 0;
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;

    Atom atom = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
    if (XGetWindowProperty(display, root, atom, 0, 1, False, AnyPropertyType,
                           &actualType, &actualFormat, &nitems, &bytesAfter, &prop) == Success && prop) {
        activeWindow = *(Window *)prop;
        XFree(prop);
    }

    return activeWindow;
}

#pragma mark - NSMenuDelegate (system menu population)

- (void)systemMenuDidBeginTracking:(NSNotification *)note
{
    NSMenu *menu = (NSMenu *)[note object];
    if (menu != self.systemMenu) return;
    /* The menu is now tracked; populateSystemMenu is deferred to
       mainMenuDidEndTracking: so we never restructure the live menu. */
    self.menuTracking = YES;
}

- (void)menuWillOpen:(NSMenu *)menu
{
    (void)menu;
}

- (void)noteMenuBarPressed
{
    [self.protocolManager noteMenuBarTrackingForWindow:self.currentWindowId
                                                   pid:self.currentWindowPID];
}

/* Called via NSMenuDidBeginTrackingNotification for the main menu.
   GNUstep's NSMenuView does not call the menuWillOpen: delegate method and
   does not post NSMenuDidBeginTrackingNotification for submenus (they use
   _trackWithEvent: internally).  So we observe the notification on the main
   menu itself and refresh when the user begins interacting with the menu bar.

   The notification is posted at the top of NSMenuView -trackWithEvent:,
   before the first tracking iteration attaches the dropdown submenu.  We must
   make enabled/checkmark states current synchronously here: an asynchronous
   refresh lands after the dropdown has been drawn, so the first open always
   shows the stale states and the user has to open the menu twice to see them
   update.

   refreshMenuStateForWindow: makes a synchronous DO call to the client (Eau),
   which blocks the main thread until the remote returns.  That is intentional
   and bounded (the connection request timeout is 0.3 s; a responsive client
   answers in a few ms).  Blocking here is safe because the dropdown has not
   been drawn yet - the states we apply now are exactly the ones the user sees
   on the first open.

   To avoid this small block on every single click we skip the pull while the
   window's states are still fresh (STATE_REFRESH_TTL) - handleFocusChange:
   pre-warms them on window switch, and the client pushes state changes
   directly via updateMenuEnabledStatesForWindow:. */
- (void)mainMenuDidBeginTracking:(NSNotification *)note
{
    (void)note;
    /* Mark tracking so populateSystemMenu never restructures the live menu. */
    self.menuTracking = YES;
    unsigned long windowId = self.currentWindowId;

    /* Before any freshness gate: the client must hear of every press, as it
       would of any other outside click, not only of those that pull states.
       MenuBarWindow reports presses too; this also covers tracking that
       starts without one. */
    [self noteMenuBarPressed];

    if (windowId == 0) {
        /* Application-level menu (windowless app): refresh enabled/checkmark
           states on first open the same way the window path does.  The
           refresh returns without a synchronous pull while the states are
           still fresh (STATE_REFRESH_TTL), so this is cheap on repeat opens. */
        pid_t pid = self.currentWindowPID;
        if (pid != 0 && [self.protocolManager hasApplicationMenuForPID:pid]) {
            [self.protocolManager refreshApplicationMenuStateForPID:pid];
        }
        return;
    }
    if (![self.protocolManager hasMenuForWindow:windowId]) return;

    if ([self.protocolManager menuStatesAreFreshForWindow:windowId
                                               withinTTL:STATE_REFRESH_TTL]) {
        return;
    }

    [self.protocolManager refreshMenuStateForWindow:windowId];
}

/* Close the first-level dropdown right after the menu bar finishes tracking.
   See the observer registration in setupMenuViewWithMenu: for why GNUstep
   leaves the panel mapped; closing it here prevents the wedge from ever
   forming.  Uses a delayed perform so the dropdown's own teardown (posted
   inside trackWithEvent:) has finished first. */
- (void)mainMenuDidEndTracking:(NSNotification *)note
{
    (void)note;
    /* Tracking has ended - the menu can now be safely restructured.  Refresh
       the Applications launcher here (non-tracking) so a freshly installed app
       shows on the next open, without ever mutating a tracked menu. */
    self.menuTracking = NO;
    [self populateSystemMenu];
    [self refreshMenuItemsFolder];
    [self performSelector:@selector(closeOpenMenuTracking)
               withObject:nil
               afterDelay:0.0];
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if ([menu isKindOfClass:[MenuItemsFolderMenu class]]) {
        [self fillMenuItemsFolderMenu:(MenuItemsFolderMenu *)menu];
        return;
    }
    /* The System Preferences submenu is populated at build time; this guard
       catches a stale cache so the submenu stays current without re-scanning
       on every open. */
    if (menu == self.systemPrefsSubmenu) {
        if (!self.systemPrefsSubmenuPopulated) {
            [self populatePrefPanesSubmenu];
        }
        return;
    }

    /* Populate system menu but with throttling to avoid CPU thrashing from
       GNUstep calling menuNeedsUpdate: on every run-loop cycle for every
       submenu that has a delegate. */
    if (menu != self.systemMenu) {
        return;
    }

    NSDebugLog(@"AppMenuWidget: menuNeedsUpdate called for system menu");

    /* Throttle updates to avoid repeated app tree scanning. */
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.lastSystemMenuUpdateTime < 0.5) {
        /* Throttled - skip. */
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: menuNeedsUpdate throttled");
        return;
    }
    self.lastSystemMenuUpdateTime = now;

    [self populateSystemMenu];
}

- (void)populateSystemMenu
{
    NSMenu *menu = self.systemMenu;
    if (!menu) {
        NSLog(@"AppMenuWidget: populateSystemMenu - no systemMenu");
        return;
    }

    /* Never restructure the live, tracked menu; the callers that open the
       menu set menuTracking, and the deferred repopulate happens on end. */
    if (self.menuTracking) {
        NSDebugLog(@"AppMenuWidget: populateSystemMenu skipped (menu tracking)");
        return;
    }

    NSDebugLLog(@"gwcomp", @"AppMenuWidget: populateSystemMenu called");

    /* Use cached app tree if fresh enough. */
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    BOOL cacheValid = (self.cachedAppBundleTree && (now - self.cachedAppBundleTreeTime) < SYSTEM_MENU_CACHE_TTL);

    /* Already populated with current cache - skip. */
    if (cacheValid && self.systemMenuPopulatedFromCache) {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: populateSystemMenu skipped (cached), has %ld items", (long)[menu numberOfItems]);
        return;
    }

    NSDebugLLog(@"gwcomp", @"AppMenuWidget: populateSystemMenu proceeding (cacheValid=%d, populated=%d)", cacheValid, self.systemMenuPopulatedFromCache);

    /* The dynamic "Applications" submenu lives above System Preferences: it is
       inserted there on first population and replaced on refresh.  The power
       actions (Restart.../Shut Down.../Log Out...) are permanent and survive. */
    NSArray *items = [menu itemArray];
    NSInteger startIndex = 1;
    NSInteger appsIndex = NSNotFound;
    for (NSUInteger i = 0; i < [items count]; i++) {
        NSString *title = [[items objectAtIndex:i] title];
        if ([title isEqualToString:NSLocalizedString(@"System Preferences", nil)]) {
            startIndex = (NSInteger)i;
        } else if ([title isEqualToString:NSLocalizedString(@"Applications", nil)]) {
            appsIndex = (NSInteger)i;
        }
    }
    if (appsIndex != NSNotFound) {
        [menu removeItemAtIndex:appsIndex];
        if (appsIndex < startIndex) startIndex--;
    }

    NSDictionary *appTree;
    BOOL treeChanged = NO;
    if (cacheValid) {
        appTree = self.cachedAppBundleTree;
    } else {
        appTree = [self scanApplicationBundleTree];
        /* The scan goes stale on a timer, but the applications installed on
           a machine hardly ever change. Rebuilding the menu only when they
           actually did saves tearing down and building up hundreds of items
           and their icons every half minute. */
        treeChanged = ![appTree isEqualToDictionary:
                        (NSDictionary *)self.cachedAppBundleTree];
        self.cachedAppBundleTree = appTree;
        self.cachedAppBundleTreeTime = now;
    }

    /* Reuse the persistent Applications submenu across rebuilds.  Only
       (re)build it when the bundle tree actually changed (or on first build);
       otherwise re-insert the very same NSMenu object.  Rebuilding from scratch
       each open allocated one NSMenuItem + one -[NSWorkspace iconForFile:] (a
       stat of every .app bundle) per installed app and then tore the whole old
       tree down again via NSMenu/NSMenuItem dealloc - a multi-hundred-object
       cascade that showed up as the bulk of Menu's CPU. */
    NSMenu *appsSubmenu = self.cachedAppsSubmenu;
    if (!appsSubmenu || treeChanged) {
        appsSubmenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Applications", nil)];
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Scanning app tree with %ld root keys", (long)[[appTree allKeys] count]);
        /* Items of a submenu built before this one get no icons any more. */
        [self.pendingIconItems removeObjectsAtIndexes:
            [self.pendingIconItems indexesOfObjectsPassingTest:
                ^BOOL(NSDictionary *pending, NSUInteger idx, BOOL *stop) {
                    (void)idx; (void)stop;
                    return [pending[@"kind"] integerValue] == PendingIconApplication;
                }]];
        [self addMenuItemsFromTree:appTree toMenu:appsSubmenu];
        self.cachedAppsSubmenu = appsSubmenu;
        [self scheduleLoadingPendingAppIcons];
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: (Re)built persistent apps submenu with %ld items", (long)[appsSubmenu numberOfItems]);
        if ([appsSubmenu numberOfItems] == 0) {
            NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"No applications found", nil)
                                                          action:nil keyEquivalent:@""];
            [none setEnabled:NO];
            [appsSubmenu addItem:none];
        }
    } else {
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Reusing cached apps submenu (%ld items)", (long)[appsSubmenu numberOfItems]);
    }

    /* -removeItemAtIndex: above leaves the cached submenu attached to the
       System menu, and attaching it again raises "submenu already has
       supermenu", which leaves the whole menu bar empty. */
    if ([appsSubmenu supermenu] != nil) {
        [appsSubmenu setSupermenu:nil];
    }

    [self addLauncherItemWithTitle:NSLocalizedString(@"Applications", nil)
                            action:nil
                 representedObject:nil
                           submenu:appsSubmenu
                            toMenu:menu
                            atIndex:startIndex];
    NSDebugLLog(@"gwcomp", @"AppMenuWidget: Inserted Applications submenu at index %ld, menu has %ld items", (long)startIndex, (long)[menu numberOfItems]);

    self.systemMenuPopulatedFromCache = YES;
}

- (void)ensureSystemMenuPopulated
{
    [self populateSystemMenu];
}

#pragma mark - Application bundle scanning (recursive with subdirectory submenus)

- (NSDictionary *)scanApplicationBundleTree
{
    NSDebugLLog(@"gwcomp", @"AppMenuWidget: scanApplicationBundleTree starting");
    NSArray *roots = @[[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"],
                       @"/Local/Applications", @"/Local/Application",
                       @"/Network/Applications", @"/Network/Application",
                       @"/Applications",
                       @"/System/Applications", @"/System/Application"];

    NSInteger (^priorityForRoot)(NSString *) = ^NSInteger(NSString *root) {
        NSString *home = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"];
        if ([root isEqualToString:home]) return 4;
        if ([root hasPrefix:@"/Local/"]) return 3;
        if ([root isEqualToString:@"/Applications"]) return 2;
        if ([root hasPrefix:@"/Network/"]) return 1;
        return 0;
    };

    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *appsByKey = [NSMutableDictionary dictionary];

    for (NSString *root in roots) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) continue;
        NSInteger rootPri = priorityForRoot(root);
        NSDebugLLog(@"gwcomp", @"AppMenuWidget: Scanning root %@ (priority %ld)", root, (long)rootPri);
        [self scanDirectory:root relativeTo:root priority:rootPri
                       into:appsByKey fileManager:fm depth:0];
    }

    NSDebugLLog(@"gwcomp", @"AppMenuWidget: Found %ld applications total", (long)[appsByKey count]);

    /* Build a tree from the flat deduplicated entries.
       Tree structure: NSDictionary where:
         @"_apps" → NSMutableArray of @{@"title":…, @"path":…} for apps at this level
         any other key → child NSDictionary (subdirectory submenu) */
    NSMutableDictionary *tree = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in [appsByKey allValues]) {
        NSArray *relPath = entry[@"relPath"];
        NSString *appPath = entry[@"path"];
        NSMutableDictionary *node = tree;
        /* Compute the absolute root path for this app entry. */
        NSString *dirPath = [appPath stringByDeletingLastPathComponent];
        for (NSUInteger i = 0; i < [relPath count]; i++) {
            dirPath = [dirPath stringByDeletingLastPathComponent];
        }
        for (NSString *component in relPath) {
            dirPath = [dirPath stringByAppendingPathComponent:component];
            NSMutableDictionary *child = node[component];
            if (!child) {
                child = [NSMutableDictionary dictionary];
                child[@"_path"] = dirPath;
                node[component] = child;
            }
            node = child;
        }
        NSMutableArray *apps = node[@"_apps"];
        if (!apps) {
            apps = [NSMutableArray array];
            node[@"_apps"] = apps;
        }
        [apps addObject:@{@"title": entry[@"title"], @"path": entry[@"path"]}];
    }

    [self sortTreeApps:tree];
    return [tree copy];
}

- (void)scanDirectory:(NSString *)dir
           relativeTo:(NSString *)root
             priority:(NSInteger)pri
                 into:(NSMutableDictionary *)appsByKey
          fileManager:(NSFileManager *)fm
                depth:(NSUInteger)depth
{
    /* Cap recursion: a symlink loop under an applications directory would
       otherwise recurse until the stack overflows. */
    if (depth > 8) return;

    NSArray *contents = [fm contentsOfDirectoryAtPath:dir error:nil];
    if (!contents) return;

    /* Compute relative path components from root to this directory. */
    NSArray *relPath;
    if ([dir length] <= [root length]) {
        relPath = @[];
    } else {
        NSString *relDir = [dir substringFromIndex:[root length]];
        if ([relDir hasPrefix:@"/"]) relDir = [relDir substringFromIndex:1];
        relPath = [relDir pathComponents];
    }

    for (NSString *entry in contents) {
        NSString *fullPath = [dir stringByAppendingPathComponent:entry];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:fullPath isDirectory:&isDir]) continue;

        if ([[entry pathExtension] isEqualToString:@"app"]) {
            /* .app bundle - deduplicate by bundle ID */
            NSString *infoPath = [fullPath stringByAppendingPathComponent:@"Contents/Info.plist"];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
            NSString *bundleID = info[@"CFBundleIdentifier"];
            NSString *key = (bundleID && [bundleID length] > 0) ? bundleID
                            : [[[entry stringByDeletingPathExtension] lowercaseString] copy];
            NSDictionary *existing = appsByKey[key];
            NSString *displayName = [[entry stringByDeletingPathExtension] copy];
            if (!existing || pri > [existing[@"priority"] integerValue]) {
                appsByKey[key] = @{@"path": fullPath, @"title": displayName,
                                   @"priority": @(pri), @"relPath": relPath};
            }
        } else if (isDir) {
            /* Subdirectory - recurse (skip hidden directories) */
            if (![entry hasPrefix:@"."]) {
                [self scanDirectory:fullPath relativeTo:root priority:pri
                               into:appsByKey fileManager:fm depth:depth + 1];
            }
        }
    }
}

- (void)sortTreeApps:(NSMutableDictionary *)tree
{
    NSMutableArray *apps = tree[@"_apps"];
    if (apps) {
        [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [[a[@"title"] lowercaseString] compare:[b[@"title"] lowercaseString]];
        }];
    }
    for (NSString *key in [tree allKeys]) {
        if ([key isEqualToString:@"_apps"]) continue;
        id child = tree[key];
        if ([child isKindOfClass:[NSMutableDictionary class]]) {
            [self sortTreeApps:child];
        }
    }
}

/* Build a launcher menu item that also carries a submenu: clicking the item
   performs `action` (targeted at self) and its representedObject is `object`;
   the item's submenu (may be nil) opens on hover/arrow.  This is the shared
   shape of the Applications folder items and the System Preferences item. */
- (NSMenuItem *)addLauncherItemWithTitle:(NSString *)title
                                  action:(SEL)action
                       representedObject:(id)object
                                 submenu:(NSMenu *)submenu
                                  toMenu:(NSMenu *)menu
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:action
                                           keyEquivalent:@""];
    [item setTarget:self];
    if (object) {
        [item setRepresentedObject:object];
    }
    /* Add the item first, then attach the submenu: GNUstep's swizzled
       setSubmenu: preserves a custom action, and auto-enabling evaluates the
       item correctly only once it belongs to a menu. */
    [menu addItem:item];
    if (submenu) {
        [item setSubmenu:submenu];
    }
    return item;
}

- (NSMenuItem *)addLauncherItemWithTitle:(NSString *)title
                                  action:(SEL)action
                       representedObject:(id)object
                                 submenu:(NSMenu *)submenu
                                  toMenu:(NSMenu *)menu
                                 atIndex:(NSInteger)index
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:action
                                           keyEquivalent:@""];
    [item setTarget:self];
    if (object) {
        [item setRepresentedObject:object];
    }
    if (index >= 0 && index <= (NSInteger)[menu numberOfItems]) {
        [menu insertItem:item atIndex:index];
    } else {
        [menu addItem:item];
    }
    if (submenu) {
        [item setSubmenu:submenu];
    }
    return item;
}

/* An application's icon is stored at up to 1024x1024 - four megabytes once
   decoded - and the menu draws it at the height of a line of text. Keeping
   the icon as it came would hold all of that for every installed
   application, so it is scaled down once and only the small copy is kept.
   36 pixels is enough for the largest scale factor a menu is drawn at.

   The pixels are averaged by hand rather than drawn through a graphics
   context: drawing into a bitmap context produced empty images here, and
   -lockFocus would open a window on the display server for every icon. An
   icon that cannot be read this way is handed back untouched, so a menu
   never loses its picture over this. */
static NSImage *MenuSizedIcon(NSImage *icon)
{
    const NSInteger side = 36;
    NSBitmapImageRep *source = nil;
    NSBitmapImageRep *small;
    const unsigned char *src;
    unsigned char *dst;
    NSInteger sourceWidth, sourceHeight, samples, sourceRow, smallRow;
    NSInteger x, y;
    int wide, hasAlpha, colour;

    if (icon == nil)
        return nil;

    for (NSImageRep *rep in [icon representations]) {
        if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
            NSBitmapImageRep *bitmap = (NSBitmapImageRep *)rep;
            /* The biggest one scales down best. */
            if (source == nil || [bitmap pixelsWide] > [source pixelsWide])
                source = bitmap;
        }
    }
    if (source == nil || [source isPlanar]
        || ([source bitsPerSample] != 8 && [source bitsPerSample] != 16))
        return icon;

    sourceWidth = [source pixelsWide];
    sourceHeight = [source pixelsHigh];
    samples = [source samplesPerPixel];
    sourceRow = [source bytesPerRow];
    src = [source bitmapData];
    /* Icons come in several shapes: grey or colour, with or without a
       transparency channel, one or two bytes per sample. */
    wide = ([source bitsPerSample] == 16);
    hasAlpha = [source hasAlpha] ? 1 : 0;
    colour = (samples - hasAlpha) >= 3;
    if (src == NULL || sourceWidth <= 0 || sourceHeight <= 0)
        return icon;
    if (sourceWidth <= side && sourceHeight <= side)
        return icon;

    small = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                    pixelsWide:side
                                                    pixelsHigh:side
                                                 bitsPerSample:8
                                               samplesPerPixel:4
                                                      hasAlpha:YES
                                                      isPlanar:NO
                                                colorSpaceName:NSDeviceRGBColorSpace
                                                   bytesPerRow:0
                                                  bitsPerPixel:0];
    dst = [small bitmapData];
    if (dst == NULL)
        return icon;
    smallRow = [small bytesPerRow];

    for (y = 0; y < side; y++) {
        NSInteger firstRow = y * sourceHeight / side;
        NSInteger lastRow = MAX(firstRow + 1, (y + 1) * sourceHeight / side);

        for (x = 0; x < side; x++) {
            NSInteger firstColumn = x * sourceWidth / side;
            NSInteger lastColumn = MAX(firstColumn + 1,
                                       (x + 1) * sourceWidth / side);
            unsigned long red = 0, green = 0, blue = 0, alpha = 0, taken = 0;
            NSInteger sy, sx;
            unsigned char *out;

            for (sy = firstRow; sy < lastRow; sy++) {
                const unsigned char *row = src + sy * sourceRow;
                for (sx = firstColumn; sx < lastColumn; sx++) {
                    const unsigned char *pixel =
                        row + sx * samples * (wide ? 2 : 1);
                    unsigned value[4];
                    NSInteger sample;

                    for (sample = 0; sample < samples && sample < 4; sample++)
                        value[sample] = wide
                            ? (unsigned)(((const unsigned short *)pixel)[sample] >> 8)
                            : (unsigned)pixel[sample];

                    red += value[0];
                    green += colour ? value[1] : value[0];
                    blue += colour ? value[2] : value[0];
                    alpha += hasAlpha ? value[samples - 1] : 255;
                    taken++;
                }
            }
            if (taken == 0)
                taken = 1;

            out = dst + y * smallRow + x * 4;
            out[0] = (unsigned char)(red / taken);
            out[1] = (unsigned char)(green / taken);
            out[2] = (unsigned char)(blue / taken);
            out[3] = (unsigned char)(alpha / taken);
        }
    }

    [small setSize:NSMakeSize(side, side)];
    NSImage *scaled = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
    [scaled addRepresentation:small];
    return scaled;
}

- (void)addMenuItemsFromTree:(NSDictionary *)tree toMenu:(NSMenu *)menu
{
    /* Collect both subdirectory submenus and app items, then interleave
       them alphabetically so the list feels natural. */
    NSMutableArray *entries = [NSMutableArray array];

    for (NSString *key in [tree allKeys]) {
        if ([key isEqualToString:@"_apps"]) continue;
        if ([key isEqualToString:@"_path"]) continue;
        [entries addObject:@{@"_type": @"dir", @"_name": key, @"_tree": tree[key]}];
    }

    NSArray *apps = tree[@"_apps"];
    if (apps) {
        for (NSDictionary *app in apps) {
            [entries addObject:@{@"_type": @"app", @"_name": app[@"title"], @"_path": app[@"path"]}];
        }
    }

    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [[a[@"_name"] lowercaseString] compare:[b[@"_name"] lowercaseString]];
    }];

    for (NSDictionary *entry in entries) {
        if ([entry[@"_type"] isEqualToString:@"dir"]) {
            NSDictionary *subtree = entry[@"_tree"];
            NSString *dirPath = subtree[@"_path"];
            NSMenu *submenu = [[NSMenu alloc] initWithTitle:entry[@"_name"]];
            [self addMenuItemsFromTree:subtree toMenu:submenu];
            if ([submenu numberOfItems] > 0) {
                NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:entry[@"_name"]
                                                              action:@selector(openFolderInWorkspace:)
                                                       keyEquivalent:@""];
                [item setTarget:self];
                [item setRepresentedObject:dirPath];
                [menu addItem:item];
                [item setSubmenu:submenu];
            }
        } else {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:entry[@"_name"]
                                                          action:@selector(openApplicationBundle:)
                                                   keyEquivalent:@""];
            [item setTarget:self];
            [item setRepresentedObject:entry[@"_path"]];
            /* Show the application's icon in the menu (Eau renders it at a
               fixed size in the image column). The icon is kept: asking the
               workspace for it reads and decodes the bundle's PNG every
               time, and this menu is rebuilt whenever the scan of the
               installed applications has gone stale. Icons not read yet
               are filled in a few at a time by loadPendingAppIcons:
               decoding all of them at once took a tenth of a second at
               launch, before the menu bar could slide in. */
            NSString *bundlePath = entry[@"_path"];
            NSImage *icon = bundlePath ? [self.appIconCache objectForKey:bundlePath] : nil;
            if (icon) {
                [item setImage:icon];
            } else if (bundlePath != nil) {
                [self addPendingIconForItem:item path:bundlePath kind:PendingIconApplication];
            }
            [menu addItem:item];
        }
    }
}

- (void)addPendingIconForItem:(NSMenuItem *)item
                         path:(NSString *)path
                         kind:(PendingIconKind)kind
{
    if (self.pendingIconItems == nil) {
        self.pendingIconItems = [NSMutableArray array];
    }
    [self.pendingIconItems addObject:@{@"item": item, @"path": path,
                                       @"kind": @(kind)}];
}

- (void)scheduleLoadingPendingAppIcons
{
    if ([self.pendingIconItems count] == 0) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(loadPendingAppIcons)
                                               object:nil];
    /* The pause lets the run loop draw between batches, so the menu bar's
       slide-in and the first clicks stay smooth while icons load. */
    [self performSelector:@selector(loadPendingAppIcons)
               withObject:nil
               afterDelay:0.02];
}

/* Reads the icons of the Applications and System Preferences submenus and
   of the Menu Items folder in batches of a few milliseconds.  A menu being tracked is never changed (see menuTracking);
   loading goes on once it has closed. */
- (void)loadPendingAppIcons
{
    if (self.menuTracking) {
        [self performSelector:@selector(loadPendingAppIcons)
                   withObject:nil
                   afterDelay:0.25];
        return;
    }
    NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
    while ([self.pendingIconItems count] > 0
           && [NSDate timeIntervalSinceReferenceDate] - start < 0.004) {
        NSDictionary *pending = [self.pendingIconItems objectAtIndex:0];
        [self.pendingIconItems removeObjectAtIndex:0];
        NSMenuItem *item = pending[@"item"];
        NSString *bundlePath = pending[@"path"];
        NSImage *icon = nil;
        BOOL imageFile = [pending[@"kind"] integerValue] == PendingIconImageFile;
        if (imageFile) {
            /* Some panes ship 500x500 icons; like application icons they
               are kept only at the size a menu draws them. */
            @autoreleasepool {
                icon = MenuSizedIcon([[NSImage alloc] initWithContentsOfFile:bundlePath]);
            }
        } else {
            icon = [self.appIconCache objectForKey:bundlePath];
        }
        if (icon == nil && !imageFile) {
            /* The full-size icon comes back autoreleased: without a pool
               of its own, every decoded icon stays alive until the batch
               ends, and the heap keeps that high-water mark afterwards. */
            @autoreleasepool {
                icon = MenuSizedIcon([[NSWorkspace sharedWorkspace]
                                      iconForFile:bundlePath]);
            }
            if (icon != nil) {
                if (self.appIconCache == nil) {
                    self.appIconCache = [NSMutableDictionary dictionary];
                }
                [self.appIconCache setObject:icon forKey:bundlePath];
            }
        }
        if (icon != nil) {
            [item setImage:icon];
        }
    }
    if ([self.pendingIconItems count] > 0) {
        [self scheduleLoadingPendingAppIcons];
    } else {
        /* Decoding every application's icon is the biggest burst of
           allocations Menu makes; what it freed is given back now. */
        [MenuUtils releaseFreedHeapMemory];
    }
}

#pragma mark - Menu Items folder

/* The tag of the items the Menu Items folder adds to the system menu, so a
   refresh finds and replaces them. */
static const NSInteger MenuItemsFolderItemTag = 0x4d49;

static NSDate *FolderDate(NSString *path)
{
    return [[[NSFileManager defaultManager]
             attributesOfItemAtPath:[path stringByResolvingSymlinksInPath]
                              error:NULL] fileModificationDate];
}

/* Brings the folder's section of the system menu up to date when the
   folder changed since it was read; called when a press on the menu bar is
   about to open a menu, before the menu is tracked, and when a menu closed.
   Only the folder's date is read unless it changed. */
- (void)refreshMenuItemsFolder
{
    if (self.menuTracking || self.cachedSystemMenu == nil) {
        return;
    }
    NSDate *date = FolderDate(MenuItemsFolderPath());
    if ((date == self.menuItemsStamps[@"date"]
         || [date isEqual:self.menuItemsStamps[@"date"]])
        && self.menuItemsShownIn == self.cachedSystemMenu) {
        return;
    }
    [self showMenuItemsFolder];
}

/* Put what the Menu Items folder holds into the system menu, in a section
   of its own above Force Quit, or take the section away when the folder
   is empty.  Only the folder itself is read; the folders in it are read
   when their submenus open.  Never while the menu is tracked. */
- (void)showMenuItemsFolder
{
    NSMenu *menu = self.cachedSystemMenu;
    if (menu == nil || self.menuTracking) {
        return;
    }
    NSString *folder = MenuItemsFolderPath();
    NSDate *date = FolderDate(folder);
    self.menuItemsStamps = date ? @{@"date": date} : @{};
    NSArray *entries = MenuItemsFolderScan(folder, 0) ?: @[];
    if ([entries isEqual:self.menuItemsEntries]
        && self.menuItemsShownIn == menu) {
        return;
    }
    self.menuItemsEntries = entries;
    self.menuItemsShownIn = menu;

    for (NSInteger i = [menu numberOfItems] - 1; i >= 0; i--) {
        if ([[menu itemAtIndex:i] tag] == MenuItemsFolderItemTag) {
            [menu removeItemAtIndex:i];
        }
    }
    if ([entries count] == 0) {
        return;
    }
    NSInteger index = [menu indexOfItemWithTitle:
                       NSLocalizedString(@"Force Quit...", nil)];
    if (index < 0) {
        index = [menu numberOfItems];
    }
    for (NSDictionary *entry in entries) {
        NSMenuItem *item = [self menuItemsFolderItemForEntry:entry iconLater:YES];
        [item setTag:MenuItemsFolderItemTag];
        /* Inserted first and given its submenu after, as for the
           Applications items: auto-enabling judges an item correctly only
           once it belongs to a menu. */
        NSMenu *submenu = [item submenu];
        [item setSubmenu:nil];
        [menu insertItem:item atIndex:index++];
        if (submenu != nil) {
            [item setSubmenu:submenu];
        }
    }
    NSMenuItem *separator = (NSMenuItem *)[NSMenuItem separatorItem];
    [separator setTag:MenuItemsFolderItemTag];
    [menu insertItem:separator atIndex:index];
}

/* An item for an entry of the folder; a folder's item gets a submenu that
   is filled when it opens (menuNeedsUpdate:), so a folder is read only
   when the user looks into it, and read again if it changed since.  With
   iconLater, an icon not read yet follows a moment later, like those of the
   Applications submenu: the first one sets up the workspace's icons, which
   held up the menu bar's start.  The items of a folder being opened get
   theirs at once, since an open menu is never changed. */
- (NSMenuItem *)menuItemsFolderItemForEntry:(NSDictionary *)entry
                                  iconLater:(BOOL)iconLater
{
    NSString *path = entry[MenuItemsPathKey];
    NSMenuItem *item = [[NSMenuItem alloc]
                        initWithTitle:entry[MenuItemsTitleKey]
                               action:@selector(openMenuItemsFolderEntry:)
                        keyEquivalent:@""];
    [item setTarget:self];
    [item setRepresentedObject:path];
    NSImage *icon = [self.appIconCache objectForKey:path];
    if (icon == nil && iconLater) {
        [self addPendingIconForItem:item path:path kind:PendingIconFile];
        [self scheduleLoadingPendingAppIcons];
    } else if (icon == nil) {
        @autoreleasepool {
            icon = MenuSizedIcon([[NSWorkspace sharedWorkspace]
                                  iconForFile:path]);
        }
        if (icon != nil) {
            if (self.appIconCache == nil) {
                self.appIconCache = [NSMutableDictionary dictionary];
            }
            [self.appIconCache setObject:icon forKey:path];
        }
    }
    if (icon != nil) {
        [item setImage:icon];
    }
    if ([entry[MenuItemsFolderKey] boolValue]) {
        MenuItemsFolderMenu *submenu =
            [[MenuItemsFolderMenu alloc] initWithTitle:entry[MenuItemsTitleKey]];
        submenu.folderPath = path;
        /* Not empty until it is read: auto-enabling greys out the item of
           an empty submenu, which then could not be opened at all. */
        [self setMenuItemsFolderMenu:submenu
                             entries:@[]
                         placeholder:NSLocalizedString(@"Reading...", nil)];
        [submenu setDelegate:self];
        [item setSubmenu:submenu];
    }
    return item;
}

- (void)setMenuItemsFolderMenu:(NSMenu *)menu
                       entries:(NSArray *)entries
                   placeholder:(NSString *)placeholder
{
    while ([menu numberOfItems] > 0) {
        [menu removeItemAtIndex:0];
    }
    for (NSDictionary *entry in entries) {
        NSMenuItem *item = [self menuItemsFolderItemForEntry:entry iconLater:NO];
        NSMenu *submenu = [item submenu];
        [item setSubmenu:nil];
        [menu addItem:item];
        if (submenu != nil) {
            [item setSubmenu:submenu];
        }
    }
    if ([entries count] == 0) {
        NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:placeholder
                                                      action:NULL
                                               keyEquivalent:@""];
        [none setEnabled:NO];
        [menu addItem:none];
    }
}

/* The submenu is about to be shown: read its folder, unless it was read
   and has not changed since.  The toolkit asks before it sizes and shows
   the submenu, so it is filled while nobody sees it. */
- (void)fillMenuItemsFolderMenu:(MenuItemsFolderMenu *)menu
{
    NSDate *date = FolderDate(menu.folderPath);
    if (menu.readDate != nil && [date isEqual:menu.readDate]) {
        return;
    }
    menu.readDate = date ?: [NSDate distantPast];
    [self setMenuItemsFolderMenu:menu
                         entries:MenuItemsFolderScan(menu.folderPath, 0) ?: @[]
                     placeholder:NSLocalizedString(@"No Items", nil)];
}

/* Open what an item of the Menu Items folder stands for, as a double
   click in the file manager would: a folder in the file manager, an
   application by launching it, a document in its application. */
- (void)openMenuItemsFolderEntry:(NSMenuItem *)sender
{
    NSString *path = [sender representedObject];
    if (path == nil) {
        return;
    }
    if ([[path pathExtension] isEqualToString:@"app"]) {
        [self openApplicationBundle:sender];
        return;
    }
    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path
                                             isDirectory:&isDirectory]
        && isDirectory
        && ![[NSWorkspace sharedWorkspace] isFilePackageAtPath:path]) {
        [self openFolderInWorkspace:sender];
        return;
    }
    NSMenu *parentMenu = [sender menu];
    if ([parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }
    NSLog(@"AppMenuWidget: Opening %@ from the Menu Items folder", path);
    [NSThread detachNewThreadWithBlock:^{
        if (![[NSWorkspace sharedWorkspace] openFile:path]) {
            NSLog(@"AppMenuWidget: No application opens %@", path);
        }
    }];
}

- (void)menuDidClose:(NSMenu *)menu
{
    NSDebugLog(@"AppMenuWidget: menuDidClose: '%@'", [menu title] ?: @"(no title)");
}

- (void)menu:(NSMenu *)menu willHighlightItem:(NSMenuItem *)item
{
    (void)menu; (void)item;
}

- (BOOL)menu:(NSMenu *)menu updateItem:(NSMenuItem *)item atIndex:(NSInteger)index shouldCancel:(BOOL)shouldCancel
{
    (void)menu; (void)item; (void)index; (void)shouldCancel;
    return YES;
}

- (NSInteger)numberOfItemsInMenu:(NSMenu *)menu
{
    return [[menu itemArray] count];
}

- (NSRect)confinementRectForMenu:(NSMenu *)menu onScreen:(NSScreen *)screen
{
    (void)menu;
    return [screen frame];
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect
{
    BOOL hasMenu = (self.currentMenu && [[self.currentMenu itemArray] count] > 0);
    if (!hasMenu) {
        [[NSColor clearColor] set];
        NSRectFill([self bounds]);
        if (self.menuView) [self.menuView setHidden:YES];
        return;
    }
    if (self.menuView) [self.menuView setHidden:NO];
}

#pragma mark - Mouse events

- (void)mouseDown:(NSEvent *)theEvent
{
    if (self.menuView && self.currentMenu) {
        [self.menuView mouseDown:theEvent];
    }
    [super mouseDown:theEvent];
}

- (void)mouseUp:(NSEvent *)theEvent
{
    if (self.menuView) [self.menuView mouseUp:theEvent];
    [super mouseUp:theEvent];
}

#pragma mark - Actions

- (void)menuItemClicked:(NSMenuItem *)sender
{
    if ([sender representedObject] && [sender target]) {
        SEL action = [sender action];
        if (action && [[sender target] respondsToSelector:action]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [[sender target] performSelector:action withObject:sender];
#pragma clang diagnostic pop
            return;
        }
    }
    NSDebugLog(@"AppMenuWidget: No action handler for '%@'", [sender title]);
}

- (void)openSystemPreferences:(NSMenuItem *)sender
{
    (void)sender;
    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }

    [NSThread detachNewThreadWithBlock: ^{
        /* Prefer the System-domain app bundle over any stale Local-domain
           leftover, then fall back to name lookup.  Launch the app's
           executable directly: GNUstep's NSWorkspace openURL: on a bundle
           directory opens it as a *file* (TextEdit becomes the handler),
           which never starts the app. */
        NSArray *paths = @[@"/System/Applications/System Preferences.app",
                           @"/System/Applications/SystemPreferences.app",
                           @"/Applications/System Preferences.app",
                           @"/Applications/SystemPreferences.app"];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *execPath = nil;
        for (NSString *p in paths) {
            if ([fm fileExistsAtPath:p]) { execPath = p; break; }
        }
        if (!execPath) {
            for (NSString *name in @[@"System Preferences", @"SystemPreferences", @"System-Preferences"]) {
                NSString *p = [[NSWorkspace sharedWorkspace] fullPathForApplication:name];
                if (p) { execPath = p; break; }
            }
        }
        if (!execPath) {
            NSLog(@"AppMenuWidget: Could not find System Preferences to launch");
            return;
        }

        NSString *infoPath = [execPath stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"];
        if (![fm fileExistsAtPath:infoPath]) {
            infoPath = [execPath stringByAppendingPathComponent:@"Contents/Info.plist"];
        }
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
        NSString *execName = [info objectForKey:@"NSExecutable"];
        if (execName) {
            NSString *exe = [execPath stringByAppendingPathComponent:execName];
            if ([fm isExecutableFileAtPath:exe]) {
                [NSTask launchedTaskWithLaunchPath:exe arguments:@[]];
                return;
            }
        }
        NSString *exe = [execPath stringByAppendingPathComponent:
                         [[execPath lastPathComponent] stringByDeletingPathExtension]];
        if ([fm isExecutableFileAtPath:exe]) {
            [NSTask launchedTaskWithLaunchPath:exe arguments:@[]];
            return;
        }
        NSLog(@"AppMenuWidget: Could not find System Preferences executable to launch");
    }];
}

/* Populate the System Preferences submenu with one item per installed
   prefPane, taken from the same bundle directories SystemPreferences scans
   (User, Local and System Library/Bundles).  Called lazily the first time the
   submenu is about to open; each item launches SystemPreferences with the
   pane name as a command-line argument so the pane opens directly. */
/* The Force Quit panel is built the first time it is asked for, not when
   the menu bar starts. */
- (void)showForceQuitPanel:(id)sender
{
    [[ForceQuitPanelController sharedController] showPanel:sender];
}

- (void)populatePrefPanesSubmenu
{
    NSMenu *submenu = self.systemPrefsSubmenu;
    if (!submenu) return;

    self.systemPrefsSubmenuPopulated = YES;

    NSArray *bundleDirs = @[
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject],
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSLocalDomainMask, YES) lastObject],
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask, YES) lastObject]
    ];

    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *panesByName = [NSMutableDictionary dictionary];
    NSMutableArray *labels = [NSMutableArray array];

    for (NSString *bundlesDir in bundleDirs) {
        NSString *dir = [bundlesDir stringByAppendingPathComponent:@"Bundles"];
        NSArray *contents = [fm contentsOfDirectoryAtPath:dir error:nil];
        if (!contents) continue;

        for (NSString *entry in contents) {
            if (![[entry pathExtension] isEqualToString:@"prefPane"]) continue;
            NSString *panePath = [dir stringByAppendingPathComponent:entry];

            /* GNUstep prefPane bundles keep their metadata in
               Resources/Info-gnustep.plist; fall back to the standard
               Contents/Info.plist location. */
            NSString *infoPath = [panePath stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"];
            if (![fm fileExistsAtPath:infoPath]) {
                infoPath = [panePath stringByAppendingPathComponent:@"Contents/Info.plist"];
            }
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
            if (!info) continue;

            NSString *label = [info objectForKey:@"NSPrefPaneIconLabel"];
            if (!label || [label length] == 0) {
                label = [entry stringByDeletingPathExtension];
            } else {
                /* The name in the user's language, from the pane's
                   InfoPlist.strings, as System Preferences shows it. */
                label = [[NSBundle bundleWithPath:panePath]
                    localizedStringForKey:@"NSPrefPaneIconLabel" value:label table:@"InfoPlist"];
            }
            if (panesByName[label]) continue;   /* first occurrence wins */

            /* Icon file lives in the bundle's Resources (or Contents/Resources
               for a standard bundle layout). */
            NSString *iconName = [info objectForKey:@"NSPrefPaneIconFile"];
            NSString *iconPath = nil;
            if (iconName && [iconName length] > 0) {
                NSString *resDir = [panePath stringByAppendingPathComponent:@"Resources"];
                if (![fm fileExistsAtPath:resDir]) {
                    resDir = [panePath stringByAppendingPathComponent:@"Contents/Resources"];
                }
                NSString *candidate = [resDir stringByAppendingPathComponent:iconName];
                if ([fm fileExistsAtPath:candidate]) {
                    iconPath = candidate;
                }
            }

            panesByName[label] = @{ @"path": panePath,
                                    @"name": [entry stringByDeletingPathExtension],
                                    @"icon": iconPath ?: @"" };
            [labels addObject:label];
        }
    }

    [labels sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];

    for (NSString *label in labels) {
        NSDictionary *pane = panesByName[label];
        NSMenuItem *item = [self addLauncherItemWithTitle:label
                                                   action:@selector(openPrefPane:)
                                        representedObject:pane[@"name"]
                                                  submenu:nil
                                                   toMenu:submenu];
        /* Show the pane's icon (Eau renders it at a fixed size).  It is
           read a little later with the applications' icons: decoding them
           here held up the menu bar's slide-in at launch. */
        NSString *iconPath = pane[@"icon"];
        if (iconPath && [iconPath length] > 0) {
            [self addPendingIconForItem:item path:iconPath kind:PendingIconImageFile];
        }
    }
    [self scheduleLoadingPendingAppIcons];

    if ([submenu numberOfItems] == 0) {
        NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"No preference panes found", nil)
                                                      action:nil keyEquivalent:@""];
        [none setEnabled:NO];
        [submenu addItem:none];
    }
}

/* Launch SystemPreferences and pass the pane name as a command-line argument;
   SystemPreferences opens the named pane directly (its
   openPaneFromCommandLineArguments matches bundle name or identifier). */
- (void)openPrefPane:(NSMenuItem *)sender
{
    NSString *paneName = [sender representedObject];
    if (!paneName || [paneName length] == 0) return;

    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }

    [NSThread detachNewThreadWithBlock: ^{
        /* Resolve the System Preferences app bundle, preferring the System
           domain over any stale Local-domain leftover, then launch its
           executable with the pane name as the argument. */
        NSArray *paths = @[@"/System/Applications/System Preferences.app",
                           @"/System/Applications/SystemPreferences.app",
                           @"/Applications/System Preferences.app",
                           @"/Applications/SystemPreferences.app"];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *execPath = nil;
        for (NSString *p in paths) {
            if ([fm fileExistsAtPath:p]) { execPath = p; break; }
        }
        if (!execPath) {
            for (NSString *name in @[@"SystemPreferences", @"System Preferences", @"System-Preferences"]) {
                NSString *p = [[NSWorkspace sharedWorkspace] fullPathForApplication:name];
                if (p) { execPath = p; break; }
            }
        }
        if (!execPath) {
            NSLog(@"AppMenuWidget: Could not find System Preferences to open pane '%@'", paneName);
            return;
        }

        /* GNUstep app bundles carry the executable in the bundle root (or in
           Contents/MacOS); openPaneFromCommandLineArguments reads the pane
           from the arguments. */
        NSString *infoPath = [execPath stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"];
        if (![fm fileExistsAtPath:infoPath]) {
            infoPath = [execPath stringByAppendingPathComponent:@"Contents/Info.plist"];
        }
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
        NSString *execName = [info objectForKey:@"NSExecutable"];
        if (execName) {
            NSString *exe = [execPath stringByAppendingPathComponent:execName];
            if ([fm isExecutableFileAtPath:exe]) {
                [NSTask launchedTaskWithLaunchPath:exe arguments:@[paneName]];
                return;
            }
        }
        /* Fall back to the bundle-root executable name matching the app name. */
        NSString *exe = [execPath stringByAppendingPathComponent:
                         [[execPath lastPathComponent] stringByDeletingPathExtension]];
        if ([fm isExecutableFileAtPath:exe]) {
            [NSTask launchedTaskWithLaunchPath:exe arguments:@[paneName]];
            return;
        }
        NSLog(@"AppMenuWidget: Could not find System Preferences executable to open pane '%@'", paneName);
    }];
}

#pragma mark - Power actions (Command menu)

/* Confirms the action with the same dialog the Workspace uses, then hands the
 * actual command execution over to SystemActions (a single command chosen for
 * the operating system at hand). */
- (void)confirmSystemAction:(NSMenuItem *)sender
                      title:(NSString *)title
                    message:(NSString *)message
                 actionType:(NSString *)actionType
{
    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }

    NSLog(@"AppMenuWidget: Power action '%@' invoked, showing confirmation", actionType);

    /* Let the dropdown menu finish closing before the modal confirmation
       appears, so the dialog is not shown on top of the still-open menu. */
    NSDictionary *info = @{
        @"title": title ?: @"",
        @"message": message ?: @"",
        @"action": actionType ?: @""
    };
    [self performSelector:@selector(showPowerActionConfirmation:)
               withObject:info
               afterDelay:POWER_CONFIRM_DELAY_SECS];
}

- (void)showPowerActionConfirmation:(NSDictionary *)info
{
    NSString *title = [info objectForKey:@"title"];
    NSString *message = [info objectForKey:@"message"];
    NSString *actionType = [info objectForKey:@"action"];

    if (NSRunAlertPanel(title, message, title, NSLocalizedString(@"Cancel", nil), nil)) {
        NSLog(@"AppMenuWidget: User confirmed %@", actionType);
        if ([actionType isEqualToString:@"shutdown"]) {
            [SystemActions executeShutdown];
        } else if ([actionType isEqualToString:@"restart"]) {
            [SystemActions executeRestart];
        } else {
            [SystemActions executeLogout];
        }
    } else {
        NSLog(@"AppMenuWidget: User cancelled %@", actionType);
    }
}

- (void)sleepSystem:(NSMenuItem *)sender
{
    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }
    [SystemActions executeSleep];
}

- (void)restart:(NSMenuItem *)sender
{
    [self confirmSystemAction:sender
                        title:NSLocalizedString(@"Restart", nil)
                      message:NSLocalizedString(@"Are you sure you want to quit\nall applications and restart now?", nil)
                   actionType:@"restart"];
}

- (void)shutDown:(NSMenuItem *)sender
{
    [self confirmSystemAction:sender
                        title:NSLocalizedString(@"Shut Down", nil)
                      message:NSLocalizedString(@"Are you sure you want to quit\nall applications and shut down now?", nil)
                   actionType:@"shutdown"];
}

- (void)logOut:(NSMenuItem *)sender
{
    [self confirmSystemAction:sender
                        title:NSLocalizedString(@"Log Out", nil)
                      message:NSLocalizedString(@"Are you sure you want to quit\nall applications and log out now?", nil)
                   actionType:@"logout"];
}

- (void)openApplicationBundle:(NSMenuItem *)sender
{
    NSString *path = [sender representedObject];
    if (!path) return;

    NSLog(@"AppMenuWidget: Launching application at %@", path);

    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }

    /* The program may run already, without a window (Terminal after its
       last window closed).  Launching it reaches the program but leaves the
       previous one in front, as it has no window to show. */
    NSMutableSet *owningWindows = [NSMutableSet set];
    for (NSDictionary *app in [RunningApplicationList applicationsOwningWindows]) {
        if ([app objectForKey:@"pid"]) {
            [owningWindows addObject:[app objectForKey:@"pid"]];
        }
    }
    pid_t windowlessPID = MenuWindowlessProcessForExecutable(
        MenuBundleExecutablePath(path), [self.protocolManager applicationMenuPIDs],
        owningWindows, ^NSString *(pid_t pid) { return MenuExecutablePathForProcess(pid); });

    [NSThread detachNewThreadWithBlock: ^{
        if (windowlessPID > 0) {
            /* Told the program to come forward, the window manager makes it
               the frontmost one, and the bar shows its menu. */
            [[NSWorkspace sharedWorkspace] launchApplication:path];
            dispatch_async(dispatch_get_main_queue(), ^{
                MenuRequestApplicationActivation([MenuUtils sharedDisplay], windowlessPID);
                [self displayApplicationMenuForPID:windowlessPID];
            });
            return;
        }
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        NSString *bundleName = [[path lastPathComponent] stringByDeletingPathExtension];

        /* Try name-based lookup (works for apps in standard directories). */
        BOOL launched = NO;
        if (bundleName && [ws launchApplication:bundleName]) launched = YES;

        /* Try full path (handles apps in subdirectories like Utilities/). */
        if (!launched && [ws launchApplication:path]) launched = YES;

        NSString *infoPath = [path stringByAppendingPathComponent:@"Contents/Info.plist"];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
        NSString *bundleID = info[@"CFBundleIdentifier"];
        if (!launched && bundleID && [ws launchApplication:bundleID]) launched = YES;

        /* Launch directly via the executable inside the bundle. */
        if (!launched) {
            NSString *execName = info[@"CFBundleExecutable"];
            if (execName)
              {
                NSString *execPath = [path stringByAppendingPathComponent:
                  [@"Contents/MacOS/" stringByAppendingString: execName]];
                if ([[NSFileManager defaultManager] isExecutableFileAtPath: execPath])
                  {
                    [NSTask launchedTaskWithLaunchPath: execPath arguments: @[]];
                    launched = YES;
                  }
              }
        }

        if (!launched) {
            NSLog(@"AppMenuWidget: Failed to launch application at %@", path);
        }
    }];
}

- (void)openFolderInWorkspace:(NSMenuItem *)sender
{
    NSString *path = [sender representedObject];
    if (!path) return;

    NSLog(@"AppMenuWidget: Opening folder in Workspace: %@", path);

    NSMenu *parentMenu = [sender menu];
    if (parentMenu && [parentMenu respondsToSelector:@selector(cancelTracking)]) {
        [parentMenu performSelector:@selector(cancelTracking)];
    }

    [NSThread detachNewThreadWithBlock: ^{
        NSURL *fileURL = [NSURL fileURLWithPath:path];
        NSString *uri = [fileURL absoluteString];

        NSLog(@"AppMenuWidget: Opening folder in Workspace via D-Bus: %@", uri);

        id result = [[GNUDBusConnection sessionBus] callMethod:@"ShowFolders"
                                                    onService:@"org.freedesktop.FileManager1"
                                                  objectPath:@"/org/freedesktop/FileManager1"
                                                   interface:@"org.freedesktop.FileManager1"
                                                   arguments:@[@[uri], @""]];
        if (!result)
          {
            NSLog(@"AppMenuWidget: D-Bus ShowFolders call returned nil (FileManager1 not running?)");
          }
    }];
}

- (void)closeActiveWindow:(NSMenuItem *)sender
{
    (void)sender;
    unsigned long activeWindow = [self readActiveWindowFromX11];
    if (activeWindow == 0) return;
    [self sendAltF4ToWindow:activeWindow];
}

- (void)sendAltF4ToWindow:(unsigned long)windowId
{
    Display *display = [MenuUtils sharedDisplay];
    if (!display) return;

    Window window = (Window)windowId;
    Window root = DefaultRootWindow(display);

    XSetInputFocus(display, window, RevertToParent, CurrentTime);
    XFlush(display);

    XEvent keyEvent;
    memset(&keyEvent, 0, sizeof(keyEvent));
    keyEvent.xkey.type = KeyPress;
    keyEvent.xkey.display = display;
    keyEvent.xkey.window = window;
    keyEvent.xkey.root = root;
    keyEvent.xkey.subwindow = None;
    keyEvent.xkey.time = CurrentTime;
    keyEvent.xkey.x = 1;
    keyEvent.xkey.y = 1;
    keyEvent.xkey.x_root = 1;
    keyEvent.xkey.y_root = 1;
    keyEvent.xkey.state = Mod1Mask;
    keyEvent.xkey.keycode = XKeysymToKeycode(display, XK_F4);
    keyEvent.xkey.same_screen = True;

    XSendEvent(display, window, True, KeyPressMask, &keyEvent);
    XSendEvent(display, root, False, KeyPressMask, &keyEvent);
    keyEvent.xkey.type = KeyRelease;
    XSendEvent(display, window, True, KeyReleaseMask, &keyEvent);
    XSendEvent(display, root, False, KeyReleaseMask, &keyEvent);
    XFlush(display);
}

#pragma mark - Debug

- (void)debugLogCurrentMenuState
{
    NSLog(@"AppMenuWidget: ===== DEBUG STATE =====");
    NSLog(@"AppMenuWidget: Window: 0x%lx  App: %@", self.currentWindowId, self.currentApplicationName ?: @"(none)");
    NSLog(@"AppMenuWidget: Menu: %@  Items: %lu", self.currentMenu ? [self.currentMenu title] : @"(none)",
          self.currentMenu ? (unsigned long)[[self.currentMenu itemArray] count] : 0);
    NSLog(@"AppMenuWidget: ===== END =====");
}

#pragma mark - Shortcut re-registration

- (void)reregisterShortcutsForMenu:(NSMenu *)menu windowId:(unsigned long)windowId
{
    /* unregisterNonDirectShortcuts (called on an app switch above) clears the
     * global X11 grabs of the app's menu shortcuts; hand the menu back to the
     * protocol manager so the owning importer re-grabs them.  Without this the
     * menu shows shortcuts that do nothing (e.g. Chrome's Alt+T). */
    X11ShortcutManager *shortcuts = [X11ShortcutManager sharedManager];
    [shortcuts beginGrabBatch];
    @try {
        [[MenuProtocolManager sharedManager] reregisterShortcutsForMenu:menu
                                                               windowId:windowId];
    } @finally {
        [shortcuts endGrabBatch];
    }
}

@end
