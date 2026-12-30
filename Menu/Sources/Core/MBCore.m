/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBCore.h"
#import "MBMenuNode.h"
#import "MBNormalizeMenu.h"
#import "MBAppNames.h"
#import "MBXThread.h"
#import "MenuQuitPolicy.h"
#import "MenuInspector.h"
#import "MenuProcessLiveness.h"

/* Windows asked for their menus are remembered until they go; past this
   many the memory starts again rather than grow. */
static const NSUInteger MBAskedWindowsLimit = 512;

/* What one source registered: a program's menus, as it sent them. */
@interface MBRegistration : NSObject
@property (nonatomic, copy) NSString *client;
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, strong) MBMenuNode *menu;
@property (nonatomic, copy) NSString *source;
@end

@implementation MBRegistration
@end

/* A program that exports its menus in several ways shows the native ones,
   else those of a DBusMenu (Q100). */
enum { MBOwnMenus = 2 };
static int Precedence(NSString *source)
{
    if ([source isEqualToString:@"gtkMenus"]) {
        return 0;
    }
    return [source isEqualToString:@"dbusmenu"] ? 1 : MBOwnMenus;
}

/* The facts of one event, gathered once (Q017): the focus report and what
   the sources registered. */
@interface MBCoreFacts : NSObject <MBBarFacts>
- (instancetype)initWithReport:(MBFocusReport *)report core:(MBCore *)core;
- (NSDictionary *)recordOf:(unsigned long)window;
@end

@interface MBCore ()
- (MBRegistration *)registrationOfWindow:(unsigned long)window owner:(pid_t)owner;
- (MBRegistration *)registrationOfProgram:(pid_t)pid;
- (NSArray *)menusOf:(MBRegistration *)registration record:(NSDictionary *)record
               title:(NSString **)title;
- (NSArray *)withSystemMenu:(NSArray *)menus;
@property (nonatomic, readonly) NSArray *shownMenus;
@end

@implementation MBCoreFacts
{
    MBFocusReport *_report;
    __weak MBCore *_core;
    NSMutableDictionary *_records;
}

- (instancetype)initWithReport:(MBFocusReport *)report core:(MBCore *)core
{
    self = [super init];
    if (self) {
        _report = report;
        _core = core;
        _records = [NSMutableDictionary dictionary];
        for (NSDictionary *record in [@[ report.record ?: @{} ]
                                         arrayByAddingObjectsFromArray:report.owners ?: @[]]) {
            if (record[@"window"] != nil) {
                _records[record[@"window"]] = record;
            }
        }
    }
    return self;
}

- (NSDictionary *)recordOf:(unsigned long)window
{
    return _records[@(window)];
}

- (pid_t)frontmostApplicationPID
{
    return _report.activeApplication;
}

- (BOOL)canShowApplicationMenusOfPID:(pid_t)pid
{
    return [_core registrationOfProgram:pid] != nil;
}

- (BOOL)applicationHasMenus:(pid_t)pid
{
    return [_core registrationOfProgram:pid] != nil;
}

- (BOOL)windowHasMenus:(unsigned long)window
{
    return [_core registrationOfWindow:window owner:[[self recordOf:window][@"pid"] intValue]]
        != nil;
}

- (BOOL)canShowMenusOfWindow:(unsigned long)window
{
    return [self windowHasMenus:window];
}

- (pid_t)ownerOfWindow:(unsigned long)window
{
    pid_t pid = (pid_t)[[self recordOf:window][@"pid"] intValue];
    return pid != 0 ? pid : [_core registrationOfWindow:window owner:0].pid;
}

- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window
{
    MBCore *core = _core;
    MBRegistration *registration = [core registrationOfWindow:window owner:0];
    if (registration == nil) {
        return NO;
    }
    NSString *title = nil;
    NSArray *menus = [core withSystemMenu:[core menusOf:registration record:[self recordOf:window]
                                                   title:&title]];
    return MBMenuDiff(core.shownMenus, menus) == MBMenuChangeNone;
}

- (BOOL)addsApplicationMenuForWindow:(unsigned long)window
{
    return MenuQuitAddsMenuForRecord([self recordOf:window]);
}

- (MBFocus *)focusOfRecord:(NSDictionary *)record
{
    if (record == nil) {
        return nil;
    }
    MBFocus *focus = [[MBFocus alloc] init];
    focus.window = [record[@"window"] unsignedLongValue];
    focus.pid = (pid_t)[record[@"pid"] intValue];
    focus.applicationName = MBAppNameForWindow(record[@"class"], record[@"title"]);
    focus.isDialog = [record[@"dialog"] boolValue];
    focus.isDesktop = [record[@"desktop"] boolValue];
    MBCore *core = _core;
    focus.isMenuWindow = focus.pid == getpid()
        || (core.isOwnWindow != nil && core.isOwnWindow(focus.window));
    focus.hasRegisteredMenus = [self windowHasMenus:focus.window];
    return focus;
}

- (MBFocus *)focusOfMenuOwnerOfDialog:(MBFocus *)dialog
{
    for (NSDictionary *owner in _report.owners) {
        unsigned long window = [owner[@"window"] unsignedLongValue];
        pid_t pid = (pid_t)[owner[@"pid"] intValue];
        if ([self windowHasMenus:window]) {
            if (dialog.pid != 0 && pid != 0 && pid != dialog.pid) {
                return nil;
            }
            return [self focusOfRecord:owner];
        }
    }
    return nil;
}

- (MBFocus *)focusOfWindow:(unsigned long)window
{
    return [self focusOfRecord:[self recordOf:window]];
}

- (unsigned long)activeWindowNow
{
    return _report.window;
}

- (unsigned long)keyboardWindow
{
    return _report.keyboardWindow;
}

@end

@implementation MBCore
{
    MBFocusReport *_report;
    BOOL _tracking;
    NSArray *_heldMenus;
    NSString *_heldTitle;
    NSArray *_shownMenus;
    NSString *_shownTitle;
    /* window -> MBRegistration, and pid -> MBRegistration for the
       programs' own menus. */
    NSMutableDictionary *_windowMenus;
    NSMutableDictionary *_programMenus;
    NSMutableSet *_askedWindows;
    /* The record of the window whose menus are shown, for the Quit rules;
       nil for a program's own menus. */
    NSDictionary *_shownRecord;
    /* Windows reported gone, and registrations that came for them after
       (S39). */
    MBGoneWindows *_goneWindows;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _state = MBBarStateNothing();
        _applicationName = @"";
        _windowMenus = [NSMutableDictionary dictionary];
        _programMenus = [NSMutableDictionary dictionary];
        _askedWindows = [NSMutableSet set];
        _goneWindows = [[MBGoneWindows alloc] init];
        _processIsAlive = ^BOOL(pid_t pid) {
            return MenuProcessIsAlive(pid);
        };
    }
    return self;
}

- (NSArray *)shownMenus
{
    return _shownMenus ?: @[];
}

+ (MBMenuNode *)addedMenuForRecord:(NSDictionary *)record name:(NSString *)name
{
    return MBAddedApplicationMenu(record, name, MenuQuitAddedQuitTakesKey(record, NO));
}

#pragma mark - Registrations

/* The window's menus, unless they belong to another program than the one
   that owns the window now (a reused window id, Q006).  A program may have
   a helper process register them (Q452). */
- (MBRegistration *)registrationOfWindow:(unsigned long)window owner:(pid_t)owner
{
    MBRegistration *registration = _windowMenus[@(window)];
    if (registration != nil && owner > 0 && registration.pid > 0
        && !MenuProcessBelongsTo(registration.pid, owner)) {
        return nil;
    }
    return registration;
}

/* A program that crashed never unregisters; asked when its menus would
   be shown, so a dead program's menus never show (S04). */
- (MBRegistration *)registrationOfProgram:(pid_t)pid
{
    MBRegistration *registration = pid > 0 ? _programMenus[@(pid)] : nil;
    if (registration != nil && self.processIsAlive != nil && !self.processIsAlive(pid)) {
        /* Dropped after this event: the planner is in the middle of a
           decision. */
        [self performSelector:@selector(forgetClient:) withObject:registration.client
                   afterDelay:0];
        return nil;
    }
    return registration;
}

/* The program's name as the added menu has it (the Dock's name, else
   the tidied class), for the Quit rules and an untitled DBusMenu root. */
- (NSString *)nameForPolicy:(NSDictionary *)record
{
    NSString *name = self.nameForRecord != nil && record != nil ? self.nameForRecord(record) : nil;
    return [name length] > 0 ? name : MenuQuitFallbackName(record) ?: _applicationName;
}

- (NSArray *)menusOf:(MBRegistration *)registration record:(NSDictionary *)record
               title:(NSString **)title
{
    MBMenuNode *root = MBNormalizeMenuForBar(registration.menu,
                                             Precedence(registration.source) == MBOwnMenus,
                                             record, [self nameForPolicy:record]);
    *title = root.title;
    return root.children ?: @[];
}

- (MBRegistration *)shownRegistration
{
    if (_state.shows == MBBarShowsWindowMenus) {
        return _windowMenus[@(_state.window)];
    }
    if (_state.shows == MBBarShowsApplicationMenus) {
        return _programMenus[@(_state.pid)];
    }
    return nil;
}

- (NSString *)shownClient:(unsigned long *)window
{
    MBRegistration *registration = [self shownRegistration];
    if (window != NULL) {
        *window = _state.shows == MBBarShowsWindowMenus ? _state.window : 0;
    }
    return registration.client;
}

- (NSString *)clientForWindow:(unsigned long)window
{
    if (window != 0) {
        MBRegistration *registration = _windowMenus[@(window)];
        return registration.client;
    }
    return [self shownRegistration].client;
}

- (void)announcePrograms
{
    NSArray *pids = [[_programMenus allKeys] sortedArrayUsingSelector:@selector(compare:)];
    [self.delegate core:self applicationsWithMenus:pids];
}

/* The shown registration changed: shown again, the diff decides how. */
- (void)showAgain
{
    MBRegistration *registration = [self shownRegistration];
    if (registration == nil) {
        return;
    }
    NSString *title = nil;
    NSArray *menus = [self menusOf:registration record:_shownRecord title:&title];
    _shownSource = registration.source;
    [self show:[self withSystemMenu:menus] title:title];
}

/* What is shown went away: decided afresh for the window in front. */
- (void)reconsider
{
    [self enterState:MBBarStateNothing()];
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:_report core:self];
    [self decideForWindow:_report.window facts:facts depth:0];
    if (_state.shows == MBBarShowsNothing) {
        [self run:@[ [MBBarStep stepWithKind:MBBarStepShowSystemMenuOnly window:0 pid:0 name:nil] ]
            facts:facts depth:0];
    }
}

- (void)registerMenu:(MBMenuNode *)root forWindow:(unsigned long)window
              client:(NSString *)client pid:(pid_t)pid source:(NSString *)source
{
    if (root == nil || client == nil) {
        return;
    }
    MBRegistration *registration = [[MBRegistration alloc] init];
    registration.client = client;
    registration.pid = pid;
    registration.menu = root;
    registration.source = source;
    MBRegistration *existing = window != 0
        ? (_windowMenus[@(window)] ?: [_goneWindows heldForWindow:window]) : nil;
    if (existing != nil && Precedence(source) < Precedence(existing.source)) {
        return;
    }
    if (window != 0 && [_goneWindows hold:registration forWindow:window]) {
        /* Sent before the window went, or by a program that crashed since:
           never shown for a window that is gone (S39). */
        MenuInspectorNote(@"held", @{@"window": @(window), @"pid": @((int)pid)});
        return;
    }
    MenuInspectorNote(@"registered", @{@"window": @(window), @"pid": @((int)pid)});
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:_report core:self];
    if (window == 0) {
        BOOL known = _programMenus[@(pid)] != nil;
        _programMenus[@(pid)] = registration;
        if (!known) {
            [self announcePrograms];
        }
        if (_state.shows == MBBarShowsApplicationMenus && _state.pid == pid) {
            [self showAgain];
            return;
        }
        [self run:MBBarPlanForApplicationMenus(_state, pid, facts) facts:facts depth:0];
        return;
    }
    _windowMenus[@(window)] = registration;
    [_askedWindows removeObject:@(window)];
    if (_state.shows == MBBarShowsWindowMenus && _state.window == window) {
        [self showAgain];
        return;
    }
    [self run:MBBarPlanForRegisteredWindow(_state, window, _report.window, facts)
        facts:facts depth:0];
}

- (void)changeMenuOfWindow:(unsigned long)window client:(NSString *)client pid:(pid_t)pid
                      with:(MBMenuNode *(^)(MBMenuNode *menu))change
{
    MBRegistration *registration = window != 0 ? _windowMenus[@(window)] : _programMenus[@(pid)];
    if (registration == nil && window != 0) {
        /* A held registration keeps up with its program's changes (S39). */
        MBRegistration *held = [_goneWindows heldForWindow:window];
        if ([held.client isEqualToString:client]) {
            held.menu = change(held.menu);
        }
        return;
    }
    if (registration == nil || ![registration.client isEqualToString:client]) {
        return;
    }
    registration.menu = change(registration.menu);
    if (registration == [self shownRegistration]) {
        [self showAgain];
    }
}

- (void)unregisterWindow:(unsigned long)window client:(NSString *)client pid:(pid_t)pid
{
    NSMutableDictionary *table = window != 0 ? _windowMenus : _programMenus;
    id key = window != 0 ? @(window) : @(pid);
    MBRegistration *registration = table[key];
    if (registration == nil && window != 0) {
        MBRegistration *held = [_goneWindows heldForWindow:window];
        if (held != nil && (client == nil || [held.client isEqualToString:client])) {
            [_goneWindows dropHeldForWindow:window];
        }
        return;
    }
    if (registration == nil || (client != nil && ![registration.client isEqualToString:client])) {
        return;
    }
    BOOL shown = registration == [self shownRegistration];
    [table removeObjectForKey:key];
    if (window == 0) {
        [self announcePrograms];
    }
    if (shown) {
        [self reconsider];
    }
}

- (void)forgetClient:(NSString *)client
{
    [_goneWindows dropHeldPassingTest:^BOOL(id value) {
        return [((MBRegistration *)value).client isEqualToString:client];
    }];
    MBRegistration *shown = [self shownRegistration];
    BOOL wasShown = NO;
    BOOL programs = NO;
    for (NSMutableDictionary *table in @[ _windowMenus, _programMenus ]) {
        for (id key in [table allKeys]) {
            MBRegistration *registration = table[key];
            if ([registration.client isEqualToString:client]) {
                wasShown = wasShown || registration == shown;
                programs = programs || table == _programMenus;
                [table removeObjectForKey:key];
            }
        }
    }
    if (programs) {
        [self announcePrograms];
    }
    if (wasShown) {
        [self reconsider];
    }
}

#pragma mark - Showing

/* Puts menus on the bar, or patches the shown ones in place when only
   states changed; a menu equal to the shown one is not built again
   (Q005, Q028). */
- (void)show:(NSArray *)menus title:(NSString *)title
{
    MBMenuChange change = _shownMenus != nil && [title isEqualToString:_shownTitle]
        ? MBMenuDiff(_shownMenus, menus) : MBMenuChangeStructure;
    if (change == MBMenuChangeStates) {
        _shownMenus = menus;
        /* What was held is older than this. */
        _heldMenus = nil;
        MenuInspectorNote(@"menu", @{@"window": @(_state.window), @"states": @YES});
        [self.delegate core:self patchMenus:menus];
        return;
    }
    if (_tracking) {
        _heldMenus = menus;
        _heldTitle = title;
        return;
    }
    _heldMenus = nil;
    if (change == MBMenuChangeNone) {
        return;
    }
    _shownMenus = menus;
    _shownTitle = [title copy];
    MenuInspectorNote(@"menu", @{@"window": @(_state.window)});
    [self.delegate core:self showMenus:menus title:title];
}

- (void)enterState:(MBBarState)state
{
    _state = state;
    MenuInspectorNote(@"state", MBBarStateProperties(state));
}

- (NSArray *)withSystemMenu:(NSArray *)menus
{
    MBMenuNode *system = self.systemMenu != nil ? self.systemMenu() : nil;
    return system != nil ? [@[ system ] arrayByAddingObjectsFromArray:menus] : menus;
}

- (void)showProgramMenus:(MBRegistration *)registration state:(MBBarState)state
                    name:(NSString *)name record:(NSDictionary *)record
{
    if (registration == nil) {
        return;
    }
    _addedMenuRecord = nil;
    _shownRecord = record;
    _applicationName = [name length] > 0 ? [name copy] : @"Unknown";
    [self enterState:state];
    [self showAgain];
}

- (void)run:(NSArray<MBBarStep *> *)plan facts:(MBCoreFacts *)facts depth:(int)depth
{
    for (MBBarStep *step in plan) {
        switch (step.kind) {
            case MBBarStepShowSystemMenuOnly:
                /* Shown already: nothing is built again (Q005). */
                if (_state.shows == MBBarShowsSystemMenuOnly) {
                    break;
                }
                _addedMenuRecord = nil;
                _applicationName = @"";
                _shownSource = nil;
                [self enterState:MBBarStateSystemMenuOnly()];
                [self show:[self withSystemMenu:@[]] title:@""];
                break;
            case MBBarStepShowAddedMenu: {
                NSDictionary *record = [facts recordOf:step.window];
                NSString *name = self.nameForRecord != nil ? self.nameForRecord(record) : nil;
                if ([name length] == 0) {
                    name = MenuQuitFallbackName(record) ?: @"";
                }
                _addedMenuRecord = record;
                _applicationName = @"";
                _shownSource = nil;
                [self enterState:MBBarStateAddedMenu(step.window, [facts ownerOfWindow:step.window])];
                [self show:[self withSystemMenu:@[ [MBCore addedMenuForRecord:record name:name] ]]
                     title:@""];
                break;
            }
            case MBBarStepShowWindowMenus:
                [self showProgramMenus:_windowMenus[@(step.window)]
                                 state:MBBarStateWindowMenus(step.window,
                                                             [facts ownerOfWindow:step.window])
                                  name:step.name
                                record:[facts recordOf:step.window]];
                break;
            case MBBarStepShowApplicationMenus:
                [self showProgramMenus:[self registrationOfProgram:step.pid]
                                 state:MBBarStateApplicationMenus(step.pid)
                                  name:MBProcessName(step.pid)
                                record:nil];
                break;
            case MBBarStepFollowWindow:
                /* Once: a plan made while following cannot follow again. */
                if (depth == 0) {
                    [self decideForWindow:step.window facts:facts depth:1];
                }
                break;
        }
    }
}

- (void)decideForWindow:(unsigned long)window facts:(MBCoreFacts *)facts depth:(int)depth
{
    if (window == 0) {
        [self run:MBBarPlanForNoActiveWindow(_state, facts) facts:facts depth:depth];
        return;
    }
    MBFocus *focus = [facts focusOfWindow:window];
    if (focus != nil) {
        [self run:MBBarPlanForFocus(_state, focus, facts) facts:facts depth:depth];
    }
}

- (void)start
{
    [self enterState:MBBarStateSystemMenuOnly()];
    [self show:[self withSystemMenu:@[]] title:@""];
}

/* A program window without menus that comes forward is asked for them
   once: programs push their menus, the request only covers a Menu that
   started after them (DECISIONS.md, candidate 1). */
- (void)askForMenusOf:(NSDictionary *)record
{
    unsigned long window = [record[@"window"] unsignedLongValue];
    pid_t pid = (pid_t)[record[@"pid"] intValue];
    /* A program in a sandbox has no process number here, but its window's
       properties name its menus. */
    if (window == 0 || pid == getpid() || _windowMenus[@(window)] != nil
        || [_askedWindows containsObject:@(window)]) {
        return;
    }
    if ([_askedWindows count] >= MBAskedWindowsLimit) {
        [_askedWindows removeAllObjects];
    }
    [_askedWindows addObject:@(window)];
    [self.delegate core:self requestMenuForWindow:window pid:pid];
}

/* A window a focus report names is there (the X thread never names one it
   saw destroyed, S39): what was held for it while it was gone counts now,
   unless its program has ended meanwhile. */
- (void)windowAlive:(unsigned long)window
{
    MBRegistration *held = window != 0 ? [_goneWindows windowAlive:window] : nil;
    if (held == nil || _windowMenus[@(window)] != nil) {
        return;
    }
    if (held.pid > 0 && self.processIsAlive != nil && !self.processIsAlive(held.pid)) {
        return;
    }
    MenuInspectorNote(@"registered", @{@"window": @(window), @"pid": @((int)held.pid)});
    _windowMenus[@(window)] = held;
    [_askedWindows removeObject:@(window)];
}

- (void)handleFocusReport:(MBFocusReport *)report
{
    [self windowAlive:report.window];
    for (NSDictionary *owner in report.owners) {
        [self windowAlive:[owner[@"window"] unsignedLongValue]];
    }
    _report = report;
    MenuInspectorNote(@"focus", @{@"window": @(report.window)});
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:report core:self];
    [self decideForWindow:report.window facts:facts depth:0];
    [self askForMenusOf:report.record];
}

- (void)handleWindowGone:(unsigned long)window
{
    [_goneWindows windowGone:window];
    [_windowMenus removeObjectForKey:@(window)];
    [_askedWindows removeObject:@(window)];
    if (_report == nil) {
        return;
    }
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:_report core:self];
    [self run:MBBarPlanForWindowGone(_state, window, facts) facts:facts depth:0];
}

/* The submenu in menus that shows what node does, by its place in the
   program's own menus. */
static MBMenuNode *SubmenuLike(MBMenuNode *node, NSArray *menus)
{
    NSDictionary *token = node.token;
    for (MBMenuNode *menu in menus) {
        NSDictionary *own = [menu.token isKindOfClass:[NSDictionary class]] ? menu.token : nil;
        /* A GTK program numbers its menus (MBGMenuModel). */
        BOOL same = token[@"menu"] != nil ? [own[@"menu"] isEqual:token[@"menu"]]
            : [own[@"titles"] isEqual:token[@"titles"]]
              && [own[@"places"] isEqual:token[@"places"]];
        if (menu.children != nil && same) {
            return menu;
        }
        MBMenuNode *found = SubmenuLike(node, menu.children);
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

- (NSArray *)currentChildrenOf:(MBMenuNode *)submenu
{
    return SubmenuLike(submenu, _heldMenus ?: _shownMenus).children;
}

- (void)barMenuBeganTracking
{
    _tracking = YES;
}

- (void)systemMenuMayHaveChanged
{
    if (_shownMenus == nil || self.systemMenu == nil || _tracking) {
        return;
    }
    /* The system menu leads every menu shown (-withSystemMenu:). */
    [self show:[self withSystemMenu:[_shownMenus subarrayWithRange:NSMakeRange(1, [_shownMenus count] - 1)]] title:_shownTitle];
}

- (void)menuEndedTracking:(id)endedMenu barMenu:(id)barMenu
{
    if (!MBBarTrackingEndsWith(endedMenu, barMenu, _tracking)) {
        return;
    }
    _tracking = NO;
    if (_heldMenus != nil) {
        [self show:_heldMenus title:_heldTitle];
    }
}

@end
