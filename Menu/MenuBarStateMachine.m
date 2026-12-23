/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuBarStateMachine.h"

MenuBarState MenuBarStateNothing(void)
{
    MenuBarState state = { MenuBarShowsNothing, 0, 0 };
    return state;
}

MenuBarState MenuBarStateSystemMenuOnly(void)
{
    MenuBarState state = { MenuBarShowsSystemMenuOnly, 0, 0 };
    return state;
}

MenuBarState MenuBarStateWindowMenus(unsigned long window, pid_t pid)
{
    MenuBarState state = { MenuBarShowsWindowMenus, window, pid };
    return state;
}

MenuBarState MenuBarStateAddedMenu(unsigned long window, pid_t pid)
{
    MenuBarState state = { MenuBarShowsAddedMenu, window, pid };
    return state;
}

MenuBarState MenuBarStateApplicationMenus(pid_t pid)
{
    MenuBarState state = { MenuBarShowsApplicationMenus, 0, pid };
    return state;
}

BOOL MenuBarStateShowsWindow(MenuBarState state)
{
    return state.shows == MenuBarShowsWindowMenus || state.shows == MenuBarShowsAddedMenu;
}

BOOL MenuBarStatesEqual(MenuBarState a, MenuBarState b)
{
    return a.shows == b.shows && a.window == b.window && a.pid == b.pid;
}

NSString *MenuBarStateDescription(MenuBarState state)
{
    switch (state.shows) {
        case MenuBarShowsNothing:
            return @"nothing";
        case MenuBarShowsSystemMenuOnly:
            return @"system menu only";
        case MenuBarShowsWindowMenus:
            return [NSString stringWithFormat:@"menus of window 0x%lx (pid %d)",
                    state.window, (int)state.pid];
        case MenuBarShowsAddedMenu:
            return [NSString stringWithFormat:@"added menu of window 0x%lx (pid %d)",
                    state.window, (int)state.pid];
        case MenuBarShowsApplicationMenus:
            return [NSString stringWithFormat:@"menus of pid %d", (int)state.pid];
    }
    return @"?";
}

NSDictionary *MenuBarStateProperties(MenuBarState state)
{
    NSString *shows = @"nothing";
    switch (state.shows) {
        case MenuBarShowsNothing:
            shows = @"nothing";
            break;
        case MenuBarShowsSystemMenuOnly:
            shows = @"systemMenuOnly";
            break;
        case MenuBarShowsWindowMenus:
            shows = @"windowMenus";
            break;
        case MenuBarShowsAddedMenu:
            shows = @"addedMenu";
            break;
        case MenuBarShowsApplicationMenus:
            shows = @"applicationMenus";
            break;
    }
    return @{@"shows": shows, @"window": @(state.window), @"pid": @((int)state.pid)};
}

@implementation MenuBarFocus
@end

@interface MenuBarStep ()
@property (nonatomic, readwrite) MenuBarStepKind kind;
@property (nonatomic, readwrite) unsigned long window;
@property (nonatomic, readwrite) pid_t pid;
@property (nonatomic, readwrite, copy) NSString *name;
@end

@implementation MenuBarStep

+ (instancetype)stepWithKind:(MenuBarStepKind)kind
{
    MenuBarStep *step = [[self alloc] init];
    step.kind = kind;
    return step;
}

+ (instancetype)stepWithKind:(MenuBarStepKind)kind window:(unsigned long)window
{
    MenuBarStep *step = [self stepWithKind:kind];
    step.window = window;
    return step;
}

+ (instancetype)stepWithKind:(MenuBarStepKind)kind pid:(pid_t)pid
{
    MenuBarStep *step = [self stepWithKind:kind];
    step.pid = pid;
    return step;
}

+ (instancetype)stepWithKind:(MenuBarStepKind)kind window:(unsigned long)window
                        name:(NSString *)name
{
    MenuBarStep *step = [self stepWithKind:kind window:window];
    step.name = name;
    return step;
}

- (NSString *)description
{
    static NSString *const names[] = {
        @"ShowSystemMenuOnly", @"ShowWindowMenus", @"ShowAddedMenu",
        @"ShowApplicationMenus", @"TakeQuitKeyWhileAwaiting", @"StartAwaiting",
        @"ContinueAwaiting", @"StopAwaiting", @"RememberWindowWithoutMenus",
        @"ReleaseQuitKey", @"FollowWindow"
    };
    NSString *name = (self.kind >= 0 && self.kind <= MenuBarStepFollowWindow)
        ? names[self.kind] : @"?";
    if (self.window != 0) {
        return [NSString stringWithFormat:@"%@(0x%lx)", name, self.window];
    }
    if (self.pid != 0) {
        return [NSString stringWithFormat:@"%@(pid %d)", name, (int)self.pid];
    }
    return name;
}

@end

/* A plan in the making: the steps so far and the state and wait they leave
   the bar in, which later rules of the same event look at. */
@interface MenuBarPlanner : NSObject
@property (nonatomic, strong) NSMutableArray<MenuBarStep *> *steps;
@property (nonatomic, assign) MenuBarState state;
@property (nonatomic, assign) MenuBarAwait await;
@property (nonatomic, strong) id<MenuBarFacts> facts;
@end

@implementation MenuBarPlanner

- (instancetype)initWithState:(MenuBarState)state await:(MenuBarAwait)await
                        facts:(id<MenuBarFacts>)facts
{
    self = [super init];
    if (self) {
        _steps = [NSMutableArray array];
        _state = state;
        _await = await;
        _facts = facts;
    }
    return self;
}

- (void)add:(MenuBarStep *)step
{
    [self.steps addObject:step];
}

- (void)showSystemMenuOnly
{
    /* Once is enough in a plan; the first also gives back what the program
       shown before had taken, which matters even when the bar shows the
       system menu alone already. */
    MenuBarStep *last = [self.steps lastObject];
    if (last != nil && last.kind == MenuBarStepShowSystemMenuOnly) {
        return;
    }
    [self add:[MenuBarStep stepWithKind:MenuBarStepShowSystemMenuOnly]];
    self.state = MenuBarStateSystemMenuOnly();
    MenuBarAwait none = { 0, 0 };
    self.await = none;
}

- (void)showAddedMenuForWindow:(unsigned long)window
{
    if (MenuBarStatesEqual(self.state, MenuBarStateAddedMenu(window, self.state.pid))) {
        return;
    }
    [self add:[MenuBarStep stepWithKind:MenuBarStepShowAddedMenu window:window]];
    self.state = MenuBarStateAddedMenu(window, [self.facts ownerOfWindow:window]);
}

- (void)stopAwaiting
{
    if (self.await.window == 0) {
        return;
    }
    [self add:[MenuBarStep stepWithKind:MenuBarStepStopAwaiting]];
    MenuBarAwait none = { 0, 0 };
    self.await = none;
}

/* Wait for the menus of window, unless it got none a moment ago: then
   its program gets the menu Menu adds, if any, at once. */
- (void)awaitMenusOfWindow:(unsigned long)window
{
    if ([self.facts windowRecentlyHadNoMenus:window]) {
        if ([self.facts addsApplicationMenuForWindow:window]) {
            [self showAddedMenuForWindow:window];
        }
        return;
    }
    if (self.await.window == window) {
        return;
    }
    [self add:[MenuBarStep stepWithKind:MenuBarStepStartAwaiting window:window]];
    MenuBarAwait awaiting = { window, 0 };
    self.await = awaiting;
}

- (void)planFocus:(MenuBarFocus *)focus
{
    id<MenuBarFacts> facts = self.facts;

    /* Menu's own windows (the search box, an open menu) leave the bar as
       it is. */
    if (focus.isMenuWindow) {
        return;
    }

    /* The window manager focuses the desktop when the program in front
       closed its last window, or was chosen without a window: the program
       stays in front, and its menus win over the desktop's.  A click on
       the desktop makes Workspace the program in front, so it gets its
       own menus then. */
    if (focus.isDesktop && focus.pid != 0) {
        pid_t frontmost = [facts frontmostApplicationPID];
        if (frontmost != 0 && frontmost != focus.pid
            && [facts canShowApplicationMenusOfPID:frontmost]) {
            [self add:[MenuBarStep stepWithKind:MenuBarStepShowApplicationMenus pid:frontmost]];
            return;
        }
    }

    /* A dialog of the program shown keeps its window's menus.  There are none
       to keep when the program began with a dialog that has no menus: a main
       window that belongs to a hidden one, as many Windows programs have it,
       looks like a dialog too and brings its own. */
    BOOL bringsFirstMenus = focus.hasRegisteredMenus && self.state.shows == MenuBarShowsAddedMenu;
    if (focus.isDialog && !bringsFirstMenus && MenuBarStateShowsWindow(self.state)
        && focus.pid != 0 && focus.pid == self.state.pid) {
        return;
    }

    /* A dialog without menus, brought forward from another program, shows
       the menus of the window it belongs to. */
    if (focus.isDialog && !focus.hasRegisteredMenus) {
        MenuBarFocus *owner = [facts focusOfMenuOwnerOfDialog:focus];
        if (owner != nil) {
            focus = owner;
        }
    }

    unsigned long window = focus.window;

    /* The window shown already. */
    if (MenuBarStateShowsWindow(self.state) && window == self.state.window) {
        pid_t owner = [facts ownerOfWindow:window];
        if (![facts windowHasMenus:window]) {
            /* X hands a program started again the window ids of the one
               that just quit.  A window owned by another program now shows
               the old program's menus, whose items would act on nothing:
               put them away and wait for the new owner's. */
            if (owner == 0 || owner == self.state.pid) {
                return;
            }
            [self showSystemMenuOnly];
        } else {
            /* Same program: the menus are the same (the importer reloads
               them when they change).  Only the menu Menu added while they
               were awaited gives way to them. */
            if (owner != 0 && owner == self.state.pid
                && self.state.shows != MenuBarShowsAddedMenu) {
                return;
            }
            /* A window that does not name its program: rebuilding the bar
               on every focus change of such a window cost seconds of CPU
               over a long session, so only when its menus look different. */
            if (owner == 0 && self.state.shows == MenuBarShowsWindowMenus
                && [facts shownMenusMatchMenusOfWindow:window]) {
                return;
            }
        }
    }

    if (!focus.hasRegisteredMenus) {
        /* The program has no menus for the window but has some of its own,
           pushed by a program without windows.  The desktop has none: there
           the program in front counts. */
        pid_t applicationPID = focus.isDesktop ? [facts frontmostApplicationPID] : focus.pid;
        if (applicationPID != 0 && [facts canShowApplicationMenusOfPID:applicationPID]) {
            [self add:[MenuBarStep stepWithKind:MenuBarStepShowApplicationMenus
                                            pid:applicationPID]];
            return;
        }
        if (focus.isDesktop) {
            [self showSystemMenuOnly];
            return;
        }
        if (window != self.state.window) {
            BOOL sameProgram = focus.pid != 0 && focus.pid == self.state.pid;
            /* A window that says nothing about itself is most likely a
               popup of the program shown (a browser's restore question):
               the menus stay while its own are awaited. */
            BOOL nameless = focus.pid == 0 && [focus.applicationName length] == 0;
            if (!sameProgram && !nameless) {
                [self showSystemMenuOnly];
                /* The program's name and Quit must not wait for its menus,
                   which take up to the whole wait to come, or never come. */
                if ([facts addsApplicationMenuForWindow:window]) {
                    [self showAddedMenuForWindow:window];
                } else {
                    [self add:[MenuBarStep stepWithKind:MenuBarStepTakeQuitKeyWhileAwaiting
                                                 window:window]];
                }
            }
        }
        [self awaitMenusOfWindow:window];
        return;
    }

    [self stopAwaiting];
    if (![facts canShowMenusOfWindow:window]) {
        /* Registered, but not readable yet (a slow D-Bus answer): the
           previous program's menus go, and the window's are awaited. */
        if (window != self.state.window && self.state.window != 0) {
            [self showSystemMenuOnly];
        }
        [self awaitMenusOfWindow:window];
        return;
    }
    [self add:[MenuBarStep stepWithKind:MenuBarStepShowWindowMenus window:window
                                   name:focus.applicationName]];
}

@end

NSArray<MenuBarStep *> *MenuBarPlanForFocus(MenuBarState state, MenuBarAwait await,
                                            MenuBarFocus *focus,
                                            id<MenuBarFacts> facts)
{
    if (focus == nil) {
        return @[];
    }
    MenuBarPlanner *planner = [[MenuBarPlanner alloc] initWithState:state await:await
                                                              facts:facts];
    [planner planFocus:focus];
    return [planner.steps copy];
}

NSArray<MenuBarStep *> *MenuBarPlanForNoActiveWindow(MenuBarState state,
                                                     id<MenuBarFacts> facts)
{
    /* The "no active window" can be stale: Menu hears of active window
       changes on two paths, and the late "none" of a quick none -> window
       sequence would undo the switch to the window. */
    unsigned long active = [facts activeWindowNow];
    if (active != 0) {
        return @[ [MenuBarStep stepWithKind:MenuBarStepFollowWindow window:active] ];
    }

    /* A program without windows in front: chosen with Command-Tab, or its
       last window just closed. */
    pid_t frontmost = [facts frontmostApplicationPID];
    if (frontmost != 0 && [facts canShowApplicationMenusOfPID:frontmost]) {
        return @[ [MenuBarStep stepWithKind:MenuBarStepShowApplicationMenus pid:frontmost] ];
    }

    /* The program shown without windows quit.  Nothing tells the window
       manager of a new program in front then, so the window with the
       keyboard (usually the desktop) is followed, or nothing is shown. */
    if (state.shows == MenuBarShowsApplicationMenus && ![facts applicationHasMenus:state.pid]) {
        unsigned long keyboard = [facts keyboardWindow];
        if (keyboard != 0) {
            return @[ [MenuBarStep stepWithKind:MenuBarStepFollowWindow window:keyboard] ];
        }
        return @[ [MenuBarStep stepWithKind:MenuBarStepShowSystemMenuOnly] ];
    }

    /* The window manager reports none for a moment while a program juggles
       its windows (a browser): its menus, and their shortcuts, stay. */
    if (MenuBarStateShowsWindow(state) || state.shows == MenuBarShowsApplicationMenus) {
        return @[];
    }
    return @[ [MenuBarStep stepWithKind:MenuBarStepShowSystemMenuOnly] ];
}

NSArray<MenuBarStep *> *MenuBarPlanForAwaitTick(MenuBarState state, MenuBarAwait await,
                                                unsigned long activeWindow,
                                                NSUInteger maxAttempts,
                                                id<MenuBarFacts> facts)
{
    unsigned long window = await.window;
    if (window == 0) {
        return @[];
    }
    MenuBarPlanner *planner = [[MenuBarPlanner alloc] initWithState:state await:await
                                                              facts:facts];

    /* Another window came forward meanwhile; its own event decides. */
    if (activeWindow != window && activeWindow != 0) {
        [planner stopAwaiting];
        return [planner.steps copy];
    }

    if ([facts windowHasMenus:window]) {
        MenuBarFocus *focus = [facts focusOfWindow:window];
        if (focus == nil) {
            [planner stopAwaiting];
            return [planner.steps copy];
        }
        focus.hasRegisteredMenus = YES;
        [planner planFocus:focus];
        return [planner.steps copy];
    }

    if (await.attempts < maxAttempts) {
        [planner add:[MenuBarStep stepWithKind:MenuBarStepContinueAwaiting window:window]];
        return [planner.steps copy];
    }

    [planner add:[MenuBarStep stepWithKind:MenuBarStepRememberWindowWithoutMenus
                                    window:window]];
    [planner stopAwaiting];

    /* The bar shows another window by now: a late end of a wait must not
       take its menus, and their shortcuts, away. */
    if (state.window != 0 && state.window != window) {
        return [planner.steps copy];
    }
    /* A window without menus of the program shown (a browser's helper
       window) leaves its menus alone too. */
    if (state.window != 0) {
        pid_t owner = [facts ownerOfWindow:window];
        if (owner != 0 && owner == state.pid) {
            return [planner.steps copy];
        }
    }

    /* A program without menus gets the menu named after it, with Quit;
       else the bar shows the system menu alone and the Quit key taken
       while its menus were awaited is given back. */
    if ([facts addsApplicationMenuForWindow:window]) {
        [planner showAddedMenuForWindow:window];
        return [planner.steps copy];
    }
    if (state.shows != MenuBarShowsSystemMenuOnly) {
        [planner showSystemMenuOnly];
    }
    [planner add:[MenuBarStep stepWithKind:MenuBarStepReleaseQuitKey]];
    return [planner.steps copy];
}

NSArray<MenuBarStep *> *MenuBarPlanForRegisteredWindow(MenuBarState state, MenuBarAwait await,
                                                       unsigned long window,
                                                       unsigned long activeWindow,
                                                       id<MenuBarFacts> facts)
{
    MenuBarPlanner *planner = [[MenuBarPlanner alloc] initWithState:state await:await
                                                              facts:facts];
    if (window != 0 && await.window == window) {
        [planner stopAwaiting];
    }
    if (window == 0 || activeWindow != window) {
        return [planner.steps copy];
    }
    MenuBarFocus *focus = [facts focusOfWindow:window];
    if (focus != nil) {
        focus.hasRegisteredMenus = YES;
        [planner planFocus:focus];
    }
    return [planner.steps copy];
}

NSArray<MenuBarStep *> *MenuBarPlanForApplicationMenus(MenuBarState state, pid_t pid,
                                                       id<MenuBarFacts> facts)
{
    if (pid <= 0) {
        return @[];
    }
    /* The menus on show changed: put up the new ones. */
    if (state.shows == MenuBarShowsApplicationMenus && state.pid == pid) {
        return @[ [MenuBarStep stepWithKind:MenuBarStepShowApplicationMenus pid:pid] ];
    }
    /* A window of the program is shown; its menus are the ones that count. */
    if (MenuBarStateShowsWindow(state) && state.pid == pid) {
        return @[];
    }
    /* The program is in front without its menus on show: it came before
       them (Menu started again while it had no window).  The active window
       is looked at again, which shows them where they belong. */
    if (pid == [facts frontmostApplicationPID]) {
        return @[ [MenuBarStep stepWithKind:MenuBarStepFollowWindow
                                     window:[facts activeWindowNow]] ];
    }
    return @[];
}

BOOL MenuBarActiveWindowFilterPassesChange(MenuBarActiveWindowFilter *filter,
                                           unsigned long window, BOOL barShowsWindow)
{
    if (window == 0) {
        filter->sawNoWindow = YES;
        filter->lastForwarded = 0;
        return YES;
    }
    BOOL afterNoWindow = filter->sawNoWindow;
    filter->sawNoWindow = NO;
    if (!afterNoWindow && window == filter->lastForwarded && barShowsWindow) {
        return NO;
    }
    filter->lastForwarded = window;
    return YES;
}

BOOL MenuBarActiveWindowFilterPassesViewable(MenuBarActiveWindowFilter *filter,
                                             unsigned long window)
{
    if (window == 0 || window == filter->lastForwarded) {
        return NO;
    }
    filter->lastForwarded = window;
    return YES;
}

BOOL MenuBarTrackingEndsWith(id endedMenu, id barMenu, BOOL barTracked)
{
    if (endedMenu == nil) {
        return barTracked;
    }
    return endedMenu == barMenu;
}

MenuBarStartupDecision MenuBarStartupStepFor(MenuBarState state, NSUInteger attempt,
                                             NSUInteger maxAttempts,
                                             unsigned long desktopWindow,
                                             BOOL desktopHasMenus)
{
    /* A window or a program without windows is on show: the user or a
       program came first, and the desktop must not take its place. */
    if (state.shows != MenuBarShowsNothing && state.shows != MenuBarShowsSystemMenuOnly) {
        return MenuBarStartupStop;
    }
    if (desktopWindow == 0 || !desktopHasMenus) {
        return attempt < maxAttempts ? MenuBarStartupTryAgain : MenuBarStartupStop;
    }
    return MenuBarStartupShowDesktop;
}
