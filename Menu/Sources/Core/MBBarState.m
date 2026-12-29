/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBBarState.h"

MBBarState MBBarStateNothing(void)
{
    MBBarState state = { MBBarShowsNothing, 0, 0 };
    return state;
}

MBBarState MBBarStateSystemMenuOnly(void)
{
    MBBarState state = { MBBarShowsSystemMenuOnly, 0, 0 };
    return state;
}

MBBarState MBBarStateWindowMenus(unsigned long window, pid_t pid)
{
    MBBarState state = { MBBarShowsWindowMenus, window, pid };
    return state;
}

MBBarState MBBarStateAddedMenu(unsigned long window, pid_t pid)
{
    MBBarState state = { MBBarShowsAddedMenu, window, pid };
    return state;
}

MBBarState MBBarStateApplicationMenus(pid_t pid)
{
    MBBarState state = { MBBarShowsApplicationMenus, 0, pid };
    return state;
}

BOOL MBBarStateShowsWindow(MBBarState state)
{
    return state.shows == MBBarShowsWindowMenus || state.shows == MBBarShowsAddedMenu;
}

BOOL MBBarStatesEqual(MBBarState a, MBBarState b)
{
    return a.shows == b.shows && a.window == b.window && a.pid == b.pid;
}

NSDictionary *MBBarStateProperties(MBBarState state)
{
    static NSString *const names[] = {
        @"nothing", @"systemMenuOnly", @"windowMenus", @"addedMenu", @"applicationMenus"
    };
    NSString *shows = (state.shows >= MBBarShowsNothing && state.shows <= MBBarShowsApplicationMenus)
        ? names[state.shows] : @"nothing";
    return @{@"shows": shows, @"window": @(state.window), @"pid": @((int)state.pid)};
}

@implementation MBFocus
@end

@implementation MBBarStep

+ (instancetype)stepWithKind:(MBBarStepKind)kind window:(unsigned long)window
                         pid:(pid_t)pid name:(NSString *)name
{
    MBBarStep *step = [[self alloc] init];
    step->_kind = kind;
    step->_window = window;
    step->_pid = pid;
    step->_name = [name copy];
    return step;
}

- (NSString *)description
{
    static NSString *const names[] = {
        @"ShowSystemMenuOnly", @"ShowWindowMenus", @"ShowAddedMenu", @"ShowApplicationMenus",
        @"FollowWindow"
    };
    NSString *name = (_kind >= 0 && _kind <= MBBarStepFollowWindow) ? names[_kind] : @"?";
    if (_window != 0) {
        return [NSString stringWithFormat:@"%@(0x%lx)", name, _window];
    }
    if (_pid != 0) {
        return [NSString stringWithFormat:@"%@(pid %d)", name, (int)_pid];
    }
    return name;
}

@end

static MBBarStep *Step(MBBarStepKind kind, unsigned long window, pid_t pid)
{
    return [MBBarStep stepWithKind:kind window:window pid:pid name:nil];
}

/* A plan in the making and the state it leaves the bar in, which later
   rules of the same event look at. */
@interface MBBarPlanner : NSObject
@property (nonatomic, strong) NSMutableArray<MBBarStep *> *steps;
@property (nonatomic, assign) MBBarState state;
@property (nonatomic, strong) id<MBBarFacts> facts;
@end

@implementation MBBarPlanner

- (instancetype)initWithState:(MBBarState)state facts:(id<MBBarFacts>)facts
{
    self = [super init];
    if (self) {
        _steps = [NSMutableArray array];
        _state = state;
        _facts = facts;
    }
    return self;
}

/* Only the last thing put on the bar counts: the shell builds one menu
   per event, never the states in between (Q047). */
- (void)show:(MBBarStep *)step state:(MBBarState)state
{
    NSIndexSet *earlier = [self.steps indexesOfObjectsPassingTest:
        ^BOOL(MBBarStep *s, NSUInteger i, BOOL *stop) {
            (void)i;
            (void)stop;
            return s.kind != MBBarStepFollowWindow;
        }];
    [self.steps removeObjectsAtIndexes:earlier];
    [self.steps addObject:step];
    self.state = state;
}

- (void)showSystemMenuOnly
{
    [self show:Step(MBBarStepShowSystemMenuOnly, 0, 0) state:MBBarStateSystemMenuOnly()];
}

- (void)showAddedMenuForWindow:(unsigned long)window
{
    if (self.state.shows == MBBarShowsAddedMenu && self.state.window == window) {
        return;
    }
    [self show:Step(MBBarStepShowAddedMenu, window, 0)
         state:MBBarStateAddedMenu(window, [self.facts ownerOfWindow:window])];
}

/* What a window without menus of its own gets until they are pushed: the
   menu named after its program with Quit, else the system menu alone. */
- (void)showForWindowWithoutMenus:(unsigned long)window
{
    if ([self.facts addsApplicationMenuForWindow:window]) {
        [self showAddedMenuForWindow:window];
    } else {
        [self showSystemMenuOnly];
    }
}

- (void)planFocus:(MBFocus *)focus
{
    id<MBBarFacts> facts = self.facts;

    /* Menu's own windows (the search box, an open menu) leave the bar as
       it is (Q023). */
    if (focus.isMenuWindow) {
        return;
    }

    /* The window manager focuses the desktop when the program in front
       closed its last window: that program stays in front, and its menus
       win over the desktop's until a click on the desktop (Q024). */
    if (focus.isDesktop && focus.pid != 0) {
        pid_t frontmost = [facts frontmostApplicationPID];
        if (frontmost != 0 && frontmost != focus.pid
            && [facts canShowApplicationMenusOfPID:frontmost]) {
            [self show:Step(MBBarStepShowApplicationMenus, 0, frontmost)
                 state:MBBarStateApplicationMenus(frontmost)];
            return;
        }
    }

    /* A dialog of the program shown keeps its window's menus (Q026). */
    if (focus.isDialog && MBBarStateShowsWindow(self.state)
        && focus.pid != 0 && focus.pid == self.state.pid) {
        return;
    }

    /* A dialog without menus brought forward from another program shows
       the menus of the window it belongs to (Q018). */
    if (focus.isDialog && !focus.hasRegisteredMenus) {
        MBFocus *owner = [facts focusOfMenuOwnerOfDialog:focus];
        if (owner != nil) {
            focus = owner;
        }
    }

    unsigned long window = focus.window;

    if (MBBarStateShowsWindow(self.state) && window == self.state.window) {
        pid_t owner = [facts ownerOfWindow:window];
        if (![facts windowHasMenus:window]) {
            /* X hands a program started again the window ids of the one
               that just quit: another owner's window must not keep the old
               program's menus (Q006). */
            if (owner == 0 || owner == self.state.pid) {
                return;
            }
            [self showSystemMenuOnly];
        } else {
            /* Same program: the source pushes changes itself.  Only the
               added menu gives way to the window's own menus. */
            if (owner != 0 && owner == self.state.pid
                && self.state.shows != MBBarShowsAddedMenu) {
                return;
            }
            /* A window that names no program: only when its menus look
               different (Q005, Q068). */
            if (owner == 0 && self.state.shows == MBBarShowsWindowMenus
                && [facts shownMenusMatchMenusOfWindow:window]) {
                return;
            }
        }
    }

    if (!focus.hasRegisteredMenus) {
        /* Application menus a windowless program pushed serve its windows
           without menus; the desktop has none, the program in front counts
           for it (Q025, Q029). */
        pid_t applicationPID = focus.isDesktop ? [facts frontmostApplicationPID] : focus.pid;
        if (applicationPID != 0 && [facts canShowApplicationMenusOfPID:applicationPID]) {
            [self show:Step(MBBarStepShowApplicationMenus, 0, applicationPID)
                 state:MBBarStateApplicationMenus(applicationPID)];
            return;
        }
        if (focus.isDesktop) {
            [self showSystemMenuOnly];
            return;
        }
        if (window == self.state.window) {
            return;
        }
        /* A window that says nothing about itself is most likely a popup
           of the program shown (a browser's restore question, Q030). */
        if (focus.pid == 0 && [focus.applicationName length] == 0) {
            return;
        }
        /* Another window of the program whose own menus are shown keeps
           them while this window's are pushed. */
        if (focus.pid != 0 && focus.pid == self.state.pid
            && self.state.shows == MBBarShowsWindowMenus) {
            return;
        }
        /* The program's name and Quit do not wait for its menus, which
           may take a while or never come (Q003, Q283). */
        [self showForWindowWithoutMenus:window];
        return;
    }

    if (![facts canShowMenusOfWindow:window]) {
        /* Registered, but the menus have not arrived: never the previous
           program's menus meanwhile (Q032). */
        if (window != self.state.window) {
            [self showForWindowWithoutMenus:window];
        }
        return;
    }
    [self show:[MBBarStep stepWithKind:MBBarStepShowWindowMenus window:window pid:0
                                  name:focus.applicationName]
         state:MBBarStateWindowMenus(window, [facts ownerOfWindow:window])];
}

@end

NSArray<MBBarStep *> *MBBarPlanForFocus(MBBarState state, MBFocus *focus, id<MBBarFacts> facts)
{
    if (focus == nil) {
        return @[];
    }
    MBBarPlanner *planner = [[MBBarPlanner alloc] initWithState:state facts:facts];
    [planner planFocus:focus];
    return [planner.steps copy];
}

NSArray<MBBarStep *> *MBBarPlanForNoActiveWindow(MBBarState state, id<MBBarFacts> facts)
{
    /* A report of none that is already stale follows the window now. */
    unsigned long active = [facts activeWindowNow];
    if (active != 0) {
        return @[ Step(MBBarStepFollowWindow, active, 0) ];
    }

    /* A program without windows in front (Q035). */
    pid_t frontmost = [facts frontmostApplicationPID];
    if (frontmost != 0 && [facts canShowApplicationMenusOfPID:frontmost]) {
        return @[ Step(MBBarStepShowApplicationMenus, 0, frontmost) ];
    }

    /* The program shown without windows quit; nothing names the next
       program in front, so the window with the keyboard counts (Q036). */
    if (state.shows == MBBarShowsApplicationMenus && ![facts applicationHasMenus:state.pid]) {
        unsigned long keyboard = [facts keyboardWindow];
        if (keyboard != 0) {
            return @[ Step(MBBarStepFollowWindow, keyboard, 0) ];
        }
        return @[ Step(MBBarStepShowSystemMenuOnly, 0, 0) ];
    }

    /* None for a moment while a program juggles its windows: "no decision
       yet", its menus stay (Q033). */
    if (MBBarStateShowsWindow(state) || state.shows == MBBarShowsApplicationMenus) {
        return @[];
    }
    return @[ Step(MBBarStepShowSystemMenuOnly, 0, 0) ];
}

NSArray<MBBarStep *> *MBBarPlanForWindowGone(MBBarState state, unsigned long window,
                                             id<MBBarFacts> facts)
{
    if (window == 0 || !MBBarStateShowsWindow(state) || state.window != window) {
        return @[];
    }
    unsigned long active = [facts activeWindowNow];
    if (active != 0 && active != window) {
        return @[ Step(MBBarStepFollowWindow, active, 0) ];
    }
    pid_t frontmost = [facts frontmostApplicationPID];
    if (frontmost != 0 && [facts canShowApplicationMenusOfPID:frontmost]) {
        return @[ Step(MBBarStepShowApplicationMenus, 0, frontmost) ];
    }
    return @[ Step(MBBarStepShowSystemMenuOnly, 0, 0) ];
}

NSArray<MBBarStep *> *MBBarPlanForRegisteredWindow(MBBarState state, unsigned long window,
                                                   unsigned long activeWindow,
                                                   id<MBBarFacts> facts)
{
    if (window == 0 || activeWindow != window) {
        return @[];
    }
    MBFocus *focus = [facts focusOfWindow:window];
    if (focus == nil) {
        return @[];
    }
    focus.hasRegisteredMenus = YES;
    MBBarPlanner *planner = [[MBBarPlanner alloc] initWithState:state facts:facts];
    [planner planFocus:focus];
    return [planner.steps copy];
}

NSArray<MBBarStep *> *MBBarPlanForApplicationMenus(MBBarState state, pid_t pid,
                                                   id<MBBarFacts> facts)
{
    if (pid <= 0) {
        return @[];
    }
    if (state.shows == MBBarShowsApplicationMenus && state.pid == pid) {
        return @[ Step(MBBarStepShowApplicationMenus, 0, pid) ];
    }
    /* A window of the program is shown; its menus are the ones that count. */
    if (MBBarStateShowsWindow(state) && state.pid == pid) {
        return @[];
    }
    /* The program came to the front before its menus (Menu started again
       while it had no window): the active window is looked at again. */
    if (pid == [facts frontmostApplicationPID]) {
        return @[ Step(MBBarStepFollowWindow, [facts activeWindowNow], 0) ];
    }
    return @[];
}

BOOL MBBarTrackingEndsWith(id endedMenu, id barMenu, BOOL barTracked)
{
    if (endedMenu == nil) {
        return barTracked;
    }
    return endedMenu == barMenu;
}

const NSUInteger MBGoneWindowsLimit = 512;

@implementation MBGoneWindows
{
    /* Oldest first, for the bound; and what is held per window. */
    NSMutableArray *_order;
    NSMutableSet *_gone;
    NSMutableDictionary *_held;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _order = [NSMutableArray array];
        _gone = [NSMutableSet set];
        _held = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)forget:(NSNumber *)key
{
    [_gone removeObject:key];
    [_order removeObject:key];
    [_held removeObjectForKey:key];
}

- (void)windowGone:(unsigned long)window
{
    if (window == 0) {
        return;
    }
    /* Gone again: anything held from before belongs to the old window. */
    [self forget:@(window)];
    if ([_order count] >= MBGoneWindowsLimit) {
        [self forget:_order[0]];
    }
    [_gone addObject:@(window)];
    [_order addObject:@(window)];
}

- (BOOL)isGone:(unsigned long)window
{
    return [_gone containsObject:@(window)];
}

- (BOOL)hold:(id)value forWindow:(unsigned long)window
{
    if (![self isGone:window]) {
        return NO;
    }
    if (value != nil) {
        _held[@(window)] = value;
    }
    return YES;
}

- (id)heldForWindow:(unsigned long)window
{
    return _held[@(window)];
}

- (void)dropHeldForWindow:(unsigned long)window
{
    [_held removeObjectForKey:@(window)];
}

- (void)dropHeldPassingTest:(BOOL (^)(id value))test
{
    for (NSNumber *key in [_held allKeys]) {
        if (test(_held[key])) {
            [_held removeObjectForKey:key];
        }
    }
}

- (id)windowAlive:(unsigned long)window
{
    if (![self isGone:window]) {
        return nil;
    }
    id held = _held[@(window)];
    [self forget:@(window)];
    return held;
}

@end
