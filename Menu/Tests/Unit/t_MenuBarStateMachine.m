/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the menu bar shows, and the steps that take it there, for each
   event in each state: a window coming forward, no active window, a wait
   for a window's menus, a window registering its menus, and the look for
   the desktop at start.  The facts are a stand-in; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuBarStateMachine.h"

/* The world as the plans see it.  Manual retain/release, as Testing.h
   is; what a test makes lives until it ends. */
@interface FakeFacts : NSObject <MenuBarFacts>
@property (nonatomic, assign) pid_t frontmost;
@property (nonatomic, strong) NSMutableSet *showableApplicationMenus;
@property (nonatomic, strong) NSMutableSet *applicationsWithMenus;
@property (nonatomic, strong) NSMutableSet *windowsWithMenus;
@property (nonatomic, strong) NSMutableSet *readableWindowMenus;
@property (nonatomic, strong) NSMutableDictionary *owners;
@property (nonatomic, strong) NSMutableSet *matchingWindows;
@property (nonatomic, strong) NSMutableSet *addedMenuWindows;
@property (nonatomic, strong) NSMutableDictionary *dialogOwners;
@property (nonatomic, strong) NSMutableDictionary *focuses;
@property (nonatomic, strong) NSMutableSet *recentlyWithoutMenus;
@property (nonatomic, assign) unsigned long activeNow;
@property (nonatomic, assign) unsigned long keyboard;
@end

@implementation FakeFacts

- (instancetype)init
{
    self = [super init];
    if (self) {
        _showableApplicationMenus = [[NSMutableSet alloc] init];
        _applicationsWithMenus = [[NSMutableSet alloc] init];
        _windowsWithMenus = [[NSMutableSet alloc] init];
        _readableWindowMenus = [[NSMutableSet alloc] init];
        _owners = [[NSMutableDictionary alloc] init];
        _matchingWindows = [[NSMutableSet alloc] init];
        _addedMenuWindows = [[NSMutableSet alloc] init];
        _dialogOwners = [[NSMutableDictionary alloc] init];
        _focuses = [[NSMutableDictionary alloc] init];
        _recentlyWithoutMenus = [[NSMutableSet alloc] init];
    }
    return self;
}

- (pid_t)frontmostApplicationPID { return self.frontmost; }
- (BOOL)canShowApplicationMenusOfPID:(pid_t)pid
{
    return [self.showableApplicationMenus containsObject:@(pid)];
}
- (BOOL)applicationHasMenus:(pid_t)pid { return [self.applicationsWithMenus containsObject:@(pid)]; }
- (BOOL)windowHasMenus:(unsigned long)window { return [self.windowsWithMenus containsObject:@(window)]; }
- (BOOL)canShowMenusOfWindow:(unsigned long)window
{
    return [self.readableWindowMenus containsObject:@(window)];
}
- (pid_t)ownerOfWindow:(unsigned long)window { return [[self.owners objectForKey:@(window)] intValue]; }
- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window
{
    return [self.matchingWindows containsObject:@(window)];
}
- (BOOL)addsApplicationMenuForWindow:(unsigned long)window
{
    return [self.addedMenuWindows containsObject:@(window)];
}
- (MenuBarFocus *)focusOfMenuOwnerOfDialog:(MenuBarFocus *)dialog
{
    return [self.dialogOwners objectForKey:@(dialog.window)];
}
- (MenuBarFocus *)focusOfWindow:(unsigned long)window { return [self.focuses objectForKey:@(window)]; }
- (BOOL)windowRecentlyHadNoMenus:(unsigned long)window
{
    return [self.recentlyWithoutMenus containsObject:@(window)];
}
- (unsigned long)activeWindowNow { return self.activeNow; }
- (unsigned long)keyboardWindow { return self.keyboard; }

/* A window of pid, with or without registered menus, that the facts know
   about as well. */
- (MenuBarFocus *)window:(unsigned long)window pid:(pid_t)pid name:(NSString *)name
                   menus:(BOOL)menus
{
    MenuBarFocus *focus = [[MenuBarFocus alloc] init];
    focus.window = window;
    focus.pid = pid;
    focus.applicationName = name;
    focus.hasRegisteredMenus = menus;
    [self.owners setObject:@(pid) forKey:@(window)];
    if (menus) {
        [self.windowsWithMenus addObject:@(window)];
        [self.readableWindowMenus addObject:@(window)];
    }
    [self.focuses setObject:focus forKey:@(window)];
    return focus;
}

@end

static NSString *Plan(NSArray<MenuBarStep *> *plan)
{
    return [plan componentsJoinedByString:@", "];
}

static MenuBarAwait NotAwaiting(void)
{
    MenuBarAwait await = { 0, 0 };
    return await;
}

static MenuBarAwait Awaiting(unsigned long window, NSUInteger attempts)
{
    MenuBarAwait await = { window, attempts };
    return await;
}

static BOOL Is(NSArray<MenuBarStep *> *plan, NSString *expected)
{
    NSString *got = Plan(plan);
    if (![got isEqualToString:expected]) {
        NSLog(@"plan: got [%@], expected [%@]", got, expected);
        return NO;
    }
    return YES;
}

int main(void)
{
    @autoreleasepool {
        const pid_t editor = 100, browser = 200, terminal = 300, workspace = 400, gnustepApp = 500;
        const unsigned long editorWindow = 0x10, editorWindow2 = 0x11, browserWindow = 0x20,
                            desktop = 0x40, dialog = 0x50, gnustepWindow = 0x60, popup = 0x70;

        START_SET("a window comes forward");
        {
            FakeFacts *facts = [FakeFacts new];
            MenuBarFocus *editorFocus = [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MenuBarState showsEditor = MenuBarStateWindowMenus(editorWindow, editor);

            MenuBarFocus *own = [[MenuBarFocus alloc] init];
            own.window = 0x99;
            own.isMenuWindow = YES;
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), own, facts), @""),
                 "a window of Menu itself leaves the bar as it is");

            PASS(Is(MenuBarPlanForFocus(MenuBarStateSystemMenuOnly(), NotAwaiting(), editorFocus, facts),
                    @"ShowWindowMenus(0x10)"),
                 "a window with menus shows them");
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), editorFocus, facts), @""),
                 "the window shown already keeps its menus");

            MenuBarFocus *second = [facts window:editorWindow2 pid:editor name:@"gedit" menus:YES];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), second, facts),
                    @"ShowWindowMenus(0x11)"),
                 "another window of the same program shows its own menus");

            [facts.windowsWithMenus addObject:@(gnustepWindow)];
            MenuBarFocus *registeredUnreadable = [facts window:gnustepWindow pid:gnustepApp
                                                          name:@"Ink" menus:NO];
            registeredUnreadable.hasRegisteredMenus = YES;
            [facts.windowsWithMenus addObject:@(gnustepWindow)];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), registeredUnreadable, facts),
                    @"ShowSystemMenuOnly, StartAwaiting(0x60)"),
                 "menus registered but not readable yet: the previous program's go, the new ones are awaited");
        }
        END_SET("a window comes forward");

        START_SET("a window whose menus are awaited");
        {
            FakeFacts *facts = [FakeFacts new];
            [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MenuBarState showsEditor = MenuBarStateWindowMenus(editorWindow, editor);
            MenuBarFocus *browserFocus = [facts window:browserWindow pid:browser name:@"Firefox" menus:NO];
            [facts.addedMenuWindows addObject:@(browserWindow)];

            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), browserFocus, facts),
                    @"ShowSystemMenuOnly, ShowAddedMenu(0x20), StartAwaiting(0x20)"),
                 "another program's window without menus yet: its name and Quit at once, its menus awaited");

            MenuBarFocus *gnustepFocus = [facts window:gnustepWindow pid:gnustepApp name:@"Ink" menus:NO];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), gnustepFocus, facts),
                    @"ShowSystemMenuOnly, TakeQuitKeyWhileAwaiting(0x60), StartAwaiting(0x60)"),
                 "a program Menu adds no menu for gets Command-Q while its menus are awaited");

            MenuBarFocus *sameProgram = [facts window:editorWindow2 pid:editor name:@"gedit" menus:NO];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), sameProgram, facts),
                    @"StartAwaiting(0x11)"),
                 "a window of the program shown keeps its menus while its own are awaited");

            MenuBarFocus *nameless = [[MenuBarFocus alloc] init];
            nameless.window = popup;
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), nameless, facts),
                    @"StartAwaiting(0x70)"),
                 "a window that says nothing about itself keeps the menus on show");

            MenuBarState showsAdded = MenuBarStateAddedMenu(browserWindow, browser);
            PASS(Is(MenuBarPlanForFocus(showsAdded, Awaiting(browserWindow, 4), browserFocus, facts), @""),
                 "focus again on the window awaited changes nothing");

            [facts.recentlyWithoutMenus addObject:@(browserWindow)];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), browserFocus, facts),
                    @"ShowSystemMenuOnly, ShowAddedMenu(0x20)"),
                 "a window that got no menus lately is not awaited again");

            [facts.windowsWithMenus addObject:@(browserWindow)];
            [facts.readableWindowMenus addObject:@(browserWindow)];
            browserFocus.hasRegisteredMenus = YES;
            PASS(Is(MenuBarPlanForFocus(showsAdded, Awaiting(browserWindow, 4), browserFocus, facts),
                    @"StopAwaiting, ShowWindowMenus(0x20)"),
                 "the program's own menus replace the menu Menu added");
        }
        END_SET("a window whose menus are awaited");

        START_SET("the desktop and programs without windows");
        {
            FakeFacts *facts = [FakeFacts new];
            MenuBarFocus *desktopFocus = [facts window:desktop pid:workspace name:@"Workspace" menus:YES];
            desktopFocus.isDesktop = YES;
            [facts.showableApplicationMenus addObject:@(terminal)];
            [facts.applicationsWithMenus addObject:@(terminal)];

            facts.frontmost = terminal;
            PASS(Is(MenuBarPlanForFocus(MenuBarStateSystemMenuOnly(), NotAwaiting(), desktopFocus, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "the desktop focused after the last window closed shows the program still in front");
            facts.frontmost = workspace;
            PASS(Is(MenuBarPlanForFocus(MenuBarStateApplicationMenus(terminal), NotAwaiting(),
                                        desktopFocus, facts),
                    @"ShowWindowMenus(0x40)"),
                 "a click on the desktop shows the desktop's menus");

            MenuBarFocus *bareDesktop = [facts window:0x41 pid:0 name:nil menus:NO];
            bareDesktop.isDesktop = YES;
            facts.frontmost = 0;
            PASS(Is(MenuBarPlanForFocus(MenuBarStateWindowMenus(editorWindow, editor), NotAwaiting(),
                                        bareDesktop, facts),
                    @"ShowSystemMenuOnly"),
                 "a desktop without menus shows the system menu alone");
            facts.frontmost = terminal;
            PASS(Is(MenuBarPlanForFocus(MenuBarStateSystemMenuOnly(), NotAwaiting(), bareDesktop, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "a desktop that names no program shows the program in front");

            MenuBarFocus *terminalHelper = [facts window:0x80 pid:terminal name:@"Terminal" menus:NO];
            PASS(Is(MenuBarPlanForFocus(MenuBarStateSystemMenuOnly(), NotAwaiting(), terminalHelper, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "a window without menus of a program with menus of its own shows those");
        }
        END_SET("the desktop and programs without windows");

        START_SET("dialogs and windows used again");
        {
            FakeFacts *facts = [FakeFacts new];
            MenuBarFocus *editorFocus = [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MenuBarState showsEditor = MenuBarStateWindowMenus(editorWindow, editor);

            MenuBarFocus *ownDialog = [facts window:dialog pid:editor name:@"gedit" menus:NO];
            ownDialog.isDialog = YES;
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), ownDialog, facts), @""),
                 "a dialog of the program shown keeps its window's menus");

            /* Many Windows programs open with a dialog that has no menus, and
               their main window belongs to a hidden window. */
            MenuBarFocus *mainWindow = [facts window:0x52 pid:editor name:@"gedit" menus:YES];
            mainWindow.isDialog = YES;
            PASS(Is(MenuBarPlanForFocus(MenuBarStateAddedMenu(dialog, editor), NotAwaiting(), mainWindow, facts),
                    @"ShowWindowMenus(0x52)"),
                 "a window with menus of its own gets them after a dialog without");
            PASS(Is(MenuBarPlanForRegisteredWindow(MenuBarStateAddedMenu(dialog, editor), NotAwaiting(), 0x52, 0x52,
                                                   facts), @"ShowWindowMenus(0x52)"),
                 "also when they come after the window");
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), mainWindow, facts), @""),
                 "and leaves the menus of another window alone");

            [facts window:browserWindow pid:browser name:@"GIMP" menus:YES];
            MenuBarFocus *ownerFocus = [facts.focuses objectForKey:@(browserWindow)];
            MenuBarFocus *otherDialog = [facts window:0x51 pid:browser name:@"GIMP" menus:NO];
            otherDialog.isDialog = YES;
            [facts.dialogOwners setObject:ownerFocus forKey:@(0x51)];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), otherDialog, facts),
                    @"ShowWindowMenus(0x20)"),
                 "a dialog without menus of another program shows its window's menus");

            [facts.owners setObject:@(0) forKey:@(editorWindow)];
            [facts.matchingWindows addObject:@(editorWindow)];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), editorFocus, facts), @""),
                 "a window that names no program keeps menus that look the same");
            [facts.matchingWindows removeObject:@(editorWindow)];
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), editorFocus, facts),
                    @"ShowWindowMenus(0x10)"),
                 "and is shown again when they changed");

            /* The editor quit and a new program got its window id. */
            [facts.windowsWithMenus removeObject:@(editorWindow)];
            [facts.readableWindowMenus removeObject:@(editorWindow)];
            [facts.owners setObject:@(browser) forKey:@(editorWindow)];
            MenuBarFocus *reused = [facts.focuses objectForKey:@(editorWindow)];
            reused.pid = browser;
            reused.hasRegisteredMenus = NO;
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), reused, facts),
                    @"ShowSystemMenuOnly, TakeQuitKeyWhileAwaiting(0x10), StartAwaiting(0x10)"),
                 "a window id taken over by another program drops the old program's menus");
            [facts.owners setObject:@(editor) forKey:@(editorWindow)];
            reused.pid = editor;
            PASS(Is(MenuBarPlanForFocus(showsEditor, NotAwaiting(), reused, facts), @""),
                 "the same program's window keeps its menus while they are being replaced");
        }
        END_SET("dialogs and windows used again");

        START_SET("no active window");
        {
            FakeFacts *facts = [FakeFacts new];
            MenuBarState showsEditor = MenuBarStateWindowMenus(editorWindow, editor);
            facts.activeNow = editorWindow2;
            PASS(Is(MenuBarPlanForNoActiveWindow(showsEditor, facts), @"FollowWindow(0x11)"),
                 "a stale report of no active window follows the active window instead");
            facts.activeNow = 0;
            PASS(Is(MenuBarPlanForNoActiveWindow(showsEditor, facts), @""),
                 "the menus on show stay while a program juggles its windows");
            PASS(Is(MenuBarPlanForNoActiveWindow(MenuBarStateNothing(), facts), @"ShowSystemMenuOnly"),
                 "with nothing on show the system menu comes");

            [facts.showableApplicationMenus addObject:@(terminal)];
            [facts.applicationsWithMenus addObject:@(terminal)];
            facts.frontmost = terminal;
            PASS(Is(MenuBarPlanForNoActiveWindow(showsEditor, facts), @"ShowApplicationMenus(pid 300)"),
                 "a program in front without windows shows its menus");

            [facts.showableApplicationMenus removeObject:@(terminal)];
            [facts.applicationsWithMenus removeObject:@(terminal)];
            facts.keyboard = desktop;
            PASS(Is(MenuBarPlanForNoActiveWindow(MenuBarStateApplicationMenus(terminal), facts),
                    @"FollowWindow(0x40)"),
                 "when the program shown without windows quits the window with the keyboard is followed");
            facts.keyboard = 0;
            PASS(Is(MenuBarPlanForNoActiveWindow(MenuBarStateApplicationMenus(terminal), facts),
                    @"ShowSystemMenuOnly"),
                 "or the system menu alone comes");
        }
        END_SET("no active window");

        START_SET("one more wait for a window's menus");
        {
            FakeFacts *facts = [FakeFacts new];
            [facts window:browserWindow pid:browser name:@"Firefox" menus:NO];
            [facts.addedMenuWindows addObject:@(browserWindow)];
            MenuBarState showsAdded = MenuBarStateAddedMenu(browserWindow, browser);

            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, Awaiting(browserWindow, 1), editorWindow, 15, facts),
                    @"StopAwaiting"),
                 "another window in front ends the wait");
            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, Awaiting(browserWindow, 1), browserWindow, 15, facts),
                    @"ContinueAwaiting(0x20)"),
                 "no menus yet: wait once more");
            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, Awaiting(browserWindow, 1), 0, 15, facts),
                    @"ContinueAwaiting(0x20)"),
                 "a moment without an active window does not end the wait");
            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, Awaiting(browserWindow, 15), browserWindow, 15, facts),
                    @"RememberWindowWithoutMenus(0x20), StopAwaiting"),
                 "no menus in the whole wait: the menu Menu added stays");
            PASS(Is(MenuBarPlanForAwaitTick(MenuBarStateSystemMenuOnly(), Awaiting(browserWindow, 15),
                                            browserWindow, 15, facts),
                    @"RememberWindowWithoutMenus(0x20), StopAwaiting, ShowAddedMenu(0x20)"),
                 "no menus in the whole wait: the program gets the menu Menu adds");

            [facts window:gnustepWindow pid:gnustepApp name:@"Ink" menus:NO];
            PASS(Is(MenuBarPlanForAwaitTick(MenuBarStateSystemMenuOnly(), Awaiting(gnustepWindow, 15),
                                            gnustepWindow, 15, facts),
                    @"RememberWindowWithoutMenus(0x60), StopAwaiting, ReleaseQuitKey"),
                 "a program without menus Menu adds none for gives back the Quit key");
            PASS(Is(MenuBarPlanForAwaitTick(MenuBarStateApplicationMenus(terminal), Awaiting(gnustepWindow, 15),
                                            gnustepWindow, 15, facts),
                    @"RememberWindowWithoutMenus(0x60), StopAwaiting, ShowSystemMenuOnly, ReleaseQuitKey"),
                 "and the menus of the program shown before go");

            [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            PASS(Is(MenuBarPlanForAwaitTick(MenuBarStateWindowMenus(editorWindow, editor),
                                            Awaiting(browserWindow, 15), browserWindow, 15, facts),
                    @"RememberWindowWithoutMenus(0x20), StopAwaiting"),
                 "a late end of a wait leaves another window's menus alone");
            [facts window:editorWindow2 pid:editor name:@"gedit" menus:NO];
            PASS(Is(MenuBarPlanForAwaitTick(MenuBarStateWindowMenus(editorWindow2, editor),
                                            Awaiting(editorWindow2, 15), editorWindow2, 15, facts),
                    @"RememberWindowWithoutMenus(0x11), StopAwaiting"),
                 "a window without menus of the program shown keeps its menus");

            [facts.windowsWithMenus addObject:@(browserWindow)];
            [facts.readableWindowMenus addObject:@(browserWindow)];
            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, Awaiting(browserWindow, 3), browserWindow, 15, facts),
                    @"StopAwaiting, ShowWindowMenus(0x20)"),
                 "menus that arrived are shown");
            PASS(Is(MenuBarPlanForAwaitTick(showsAdded, NotAwaiting(), browserWindow, 15, facts), @""),
                 "a wait already ended does nothing");
        }
        END_SET("one more wait for a window's menus");

        START_SET("a window registers its menus");
        {
            FakeFacts *facts = [FakeFacts new];
            [facts window:browserWindow pid:browser name:@"Firefox" menus:YES];
            MenuBarState showsAdded = MenuBarStateAddedMenu(browserWindow, browser);
            PASS(Is(MenuBarPlanForRegisteredWindow(showsAdded, Awaiting(browserWindow, 2), browserWindow,
                                                   browserWindow, facts),
                    @"StopAwaiting, ShowWindowMenus(0x20)"),
                 "the active window's menus are shown at once");
            PASS(Is(MenuBarPlanForRegisteredWindow(showsAdded, Awaiting(browserWindow, 2), browserWindow,
                                                   editorWindow, facts),
                    @"StopAwaiting"),
                 "a window no longer in front only ends its wait");
            PASS(Is(MenuBarPlanForRegisteredWindow(MenuBarStateSystemMenuOnly(), NotAwaiting(), browserWindow,
                                                   editorWindow, facts),
                    @""),
                 "a window in the background changes nothing");
        }
        END_SET("a window registers its menus");

        START_SET("a program tells Menu about its menus");
        {
            FakeFacts *facts = [FakeFacts new];
            facts.frontmost = terminal;
            facts.activeNow = 0;
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateApplicationMenus(terminal), terminal, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "the menus on show are put up again when they change");
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateWindowMenus(desktop, workspace), terminal, facts),
                    @"FollowWindow"),
                 "the program in front gets its menus shown when they come after it");
            facts.activeNow = editorWindow;
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateSystemMenuOnly(), terminal, facts),
                    @"FollowWindow(0x10)"),
                 "the active window is looked at again");
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateWindowMenus(0x81, terminal), terminal, facts), @""),
                 "a window of the program on show keeps its menus");
            facts.frontmost = editor;
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateWindowMenus(editorWindow, editor), terminal, facts),
                    @""),
                 "a program going inactive sends its menus without changing the bar");
            PASS(Is(MenuBarPlanForApplicationMenus(MenuBarStateSystemMenuOnly(), 0, facts), @""),
                 "a program that does not say who it is changes nothing");
        }
        END_SET("a program tells Menu about its menus");

        START_SET("the desktop's menus at start");
        {
            PASS(MenuBarStartupStepFor(MenuBarStateSystemMenuOnly(), 0, 15, 0, NO) == MenuBarStartupTryAgain,
                 "no desktop yet: look again");
            PASS(MenuBarStartupStepFor(MenuBarStateSystemMenuOnly(), 3, 15, desktop, NO) == MenuBarStartupTryAgain,
                 "a desktop without menus yet: look again");
            PASS(MenuBarStartupStepFor(MenuBarStateSystemMenuOnly(), 15, 15, desktop, NO) == MenuBarStartupStop,
                 "the attempts are used up");
            PASS(MenuBarStartupStepFor(MenuBarStateSystemMenuOnly(), 3, 15, desktop, YES) == MenuBarStartupShowDesktop,
                 "the desktop's menus are shown");
            PASS(MenuBarStartupStepFor(MenuBarStateWindowMenus(editorWindow, editor), 3, 15, desktop, YES)
                     == MenuBarStartupStop,
                 "a window shown first keeps the bar");
            PASS(MenuBarStartupStepFor(MenuBarStateApplicationMenus(terminal), 3, 15, desktop, YES)
                     == MenuBarStartupStop,
                 "a program without windows shown first keeps the bar");
        }
        END_SET("the desktop's menus at start");

        START_SET("the end of a menu's tracking");
        {
            NSObject *bar = [[NSObject alloc] init];
            NSObject *other = [[NSObject alloc] init];
            PASS(MenuBarTrackingEndsWith(bar, bar, YES) && MenuBarTrackingEndsWith(bar, bar, NO),
                 "the bar's own menu ends the bar's tracking");
            PASS(MenuBarTrackingEndsWith(nil, bar, YES),
                 "a bar menu put away while tracked, which GNUstep no longer names, ends it too");
            PASS(!MenuBarTrackingEndsWith(nil, bar, NO),
                 "a nameless end while the bar is not tracked is someone else's");
            PASS(!MenuBarTrackingEndsWith(other, bar, YES),
                 "another menu (the search results, a menu extra) does not end it");
        }
        END_SET("the end of a menu's tracking");

        START_SET("states");
        {
            PASS(MenuBarStateShowsWindow(MenuBarStateWindowMenus(1, 2))
                     && MenuBarStateShowsWindow(MenuBarStateAddedMenu(1, 2))
                     && !MenuBarStateShowsWindow(MenuBarStateApplicationMenus(2))
                     && !MenuBarStateShowsWindow(MenuBarStateSystemMenuOnly())
                     && !MenuBarStateShowsWindow(MenuBarStateNothing()),
                 "only window menus and the added menu belong to a window");
            PASS(MenuBarStateApplicationMenus(7).window == 0 && MenuBarStateSystemMenuOnly().pid == 0,
                 "states without a window or program carry none");
        }
        END_SET("states");

        START_SET("active window reports");
        {
            MenuBarActiveWindowFilter f = {0, NO};
            PASS(MenuBarActiveWindowFilterPassesChange(&f, 0x10, NO), "a new window reaches the bar");
            PASS(!MenuBarActiveWindowFilterPassesChange(&f, 0x10, YES),
                 "the same window again, its menus shown, does not");
            PASS(MenuBarActiveWindowFilterPassesChange(&f, 0x10, NO),
                 "the same window again, its menus not shown, does");
            PASS(MenuBarActiveWindowFilterPassesChange(&f, 0, NO), "no active window reaches the bar");
            PASS(MenuBarActiveWindowFilterPassesChange(&f, 0x10, YES),
                 "the window a modal session gives back reaches the bar though its menus are shown");
            PASS(!MenuBarActiveWindowFilterPassesChange(&f, 0x10, YES),
                 "and is filtered again once seen");

            MenuBarActiveWindowFilter v = {0, NO};
            PASS(!MenuBarActiveWindowFilterPassesViewable(&v, 0), "a viewable report of no window does not");
            PASS(MenuBarActiveWindowFilterPassesViewable(&v, 0x20), "a new viewable window does");
            PASS(!MenuBarActiveWindowFilterPassesViewable(&v, 0x20), "the same viewable window does not");
            PASS(!MenuBarActiveWindowFilterPassesChange(&v, 0x20, YES),
                 "a change to the viewable window already forwarded, its menus shown, does not");
            PASS(MenuBarActiveWindowFilterPassesChange(&v, 0, NO)
                     && MenuBarActiveWindowFilterPassesViewable(&v, 0x20),
                 "after no window, the same viewable window reaches the bar again");
        }
        END_SET("active window reports");

        START_SET("states as property lists");
        PASS_EQUAL(MenuBarStateProperties(MenuBarStateNothing()),
                   (@{@"shows": @"nothing", @"window": @0, @"pid": @0}),
                   "nothing shown yet");
        PASS_EQUAL([MenuBarStateProperties(MenuBarStateSystemMenuOnly()) objectForKey:@"shows"],
                   @"systemMenuOnly", "the system menu alone");
        PASS_EQUAL(MenuBarStateProperties(MenuBarStateWindowMenus(0x2a00007, 4711)),
                   (@{@"shows": @"windowMenus", @"window": @(0x2a00007), @"pid": @4711}),
                   "a window's menus name the window and its program");
        PASS_EQUAL([MenuBarStateProperties(MenuBarStateAddedMenu(0x31, 9)) objectForKey:@"shows"],
                   @"addedMenu", "the added menu");
        PASS_EQUAL(MenuBarStateProperties(MenuBarStateApplicationMenus(321)),
                   (@{@"shows": @"applicationMenus", @"window": @0, @"pid": @321}),
                   "a windowless program's menus name only the program");
        END_SET("states as property lists");
    }
    return 0;
}
