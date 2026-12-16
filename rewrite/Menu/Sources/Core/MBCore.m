/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBCore.h"
#import "MBMenuNode.h"
#import "MBAppNames.h"
#import "MBXThread.h"
#import "MenuQuitPolicy.h"
#import "MenuInspector.h"

/* The facts of one event, gathered once (Q017): the focus report and what
   the sources registered.  Slice S2 has no sources yet, so no window and
   no program has menus of its own. */
@interface MBCoreFacts : NSObject <MBBarFacts>
- (instancetype)initWithReport:(MBFocusReport *)report core:(MBCore *)core;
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
                                         arrayByAddingObjectsFromArray:report.owners]) {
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
    (void)pid;
    return NO;
}

- (BOOL)applicationHasMenus:(pid_t)pid
{
    (void)pid;
    return NO;
}

- (BOOL)windowHasMenus:(unsigned long)window
{
    (void)window;
    return NO;
}

- (BOOL)canShowMenusOfWindow:(unsigned long)window
{
    (void)window;
    return NO;
}

- (pid_t)ownerOfWindow:(unsigned long)window
{
    return (pid_t)[[self recordOf:window][@"pid"] intValue];
}

- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window
{
    (void)window;
    return NO;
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
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _state = MBBarStateNothing();
        _applicationName = @"";
    }
    return self;
}

+ (MBMenuNode *)addedMenuForRecord:(NSDictionary *)record name:(NSString *)name
{
    BOOL key = MenuQuitAddedQuitTakesKey(record, NO);
    NSString *title = [NSString stringWithFormat:
        NSLocalizedString(@"Quit %@", @"Quit item Menu adds for a program without one"), name];
    MBMenuNode *quit = [MBMenuNode itemWithTitle:title role:MBMenuRoleQuit
                                   keyEquivalent:key ? @"q" : nil
                                       modifiers:key ? NSCommandKeyMask : 0
                                         enabled:YES token:@{@"quit": record}];
    return [MBMenuNode submenuWithTitle:name role:MBMenuRoleApplicationMenu
                               children:@[ quit ] token:nil];
}

- (void)show:(NSArray *)menus
{
    if (_tracking) {
        _heldMenus = menus;
        return;
    }
    _heldMenus = nil;
    MenuInspectorNote(@"menu", @{@"window": @(_state.window)});
    [self.delegate core:self showMenus:menus];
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
                [self enterState:MBBarStateSystemMenuOnly()];
                [self show:[self withSystemMenu:@[]]];
                break;
            case MBBarStepShowAddedMenu: {
                NSDictionary *record = [facts recordOf:step.window];
                NSString *name = self.nameForRecord != nil ? self.nameForRecord(record) : nil;
                if ([name length] == 0) {
                    name = MenuQuitFallbackName(record) ?: @"";
                }
                _addedMenuRecord = record;
                _applicationName = @"";
                [self enterState:MBBarStateAddedMenu(step.window, [facts ownerOfWindow:step.window])];
                [self show:[self withSystemMenu:@[ [MBCore addedMenuForRecord:record name:name] ]]];
                break;
            }
            case MBBarStepShowWindowMenus:
            case MBBarStepShowApplicationMenus:
                /* No source pushes menus before slice S3. */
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
    [self show:[self withSystemMenu:@[]]];
}

- (void)handleFocusReport:(MBFocusReport *)report
{
    _report = report;
    MenuInspectorNote(@"focus", @{@"window": @(report.window)});
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:report core:self];
    [self decideForWindow:report.window facts:facts depth:0];
}

- (void)handleWindowGone:(unsigned long)window
{
    if (_report == nil) {
        return;
    }
    MBCoreFacts *facts = [[MBCoreFacts alloc] initWithReport:_report core:self];
    [self run:MBBarPlanForWindowGone(_state, window, facts) facts:facts depth:0];
}

- (void)barMenuBeganTracking
{
    _tracking = YES;
}

- (void)menuEndedTracking:(id)endedMenu barMenu:(id)barMenu
{
    if (!MBBarTrackingEndsWith(endedMenu, barMenu, _tracking)) {
        return;
    }
    _tracking = NO;
    if (_heldMenus != nil) {
        [self show:_heldMenus];
    }
}

@end
