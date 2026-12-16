/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the bar shows, and the steps that take it there, for each event in
   each state: the cases of the old Menu's t_MenuBarStateMachine, changed
   where the QUIRKS dispositions change the rule (no waits for menus: the
   added menu at once, Q003, Q004, Q283; one show step per plan, Q047),
   and new ones for a window that goes away (Q042).  The facts are a
   stand-in; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBBarState.h"

/* Manual retain/release, as Testing.h is; what a test makes lives until
   it ends. */
@interface FakeFacts : NSObject <MBBarFacts>
@property (nonatomic, assign) pid_t frontmost;
@property (nonatomic, retain) NSMutableSet *showableApplicationMenus;
@property (nonatomic, retain) NSMutableSet *applicationsWithMenus;
@property (nonatomic, retain) NSMutableSet *windowsWithMenus;
@property (nonatomic, retain) NSMutableSet *readableWindowMenus;
@property (nonatomic, retain) NSMutableDictionary *owners;
@property (nonatomic, retain) NSMutableSet *matchingWindows;
@property (nonatomic, retain) NSMutableSet *addedMenuWindows;
@property (nonatomic, retain) NSMutableDictionary *dialogOwners;
@property (nonatomic, retain) NSMutableDictionary *focuses;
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
- (MBFocus *)focusOfMenuOwnerOfDialog:(MBFocus *)dialog
{
    return [self.dialogOwners objectForKey:@(dialog.window)];
}
- (MBFocus *)focusOfWindow:(unsigned long)window { return [self.focuses objectForKey:@(window)]; }
- (unsigned long)activeWindowNow { return self.activeNow; }
- (unsigned long)keyboardWindow { return self.keyboard; }

- (MBFocus *)window:(unsigned long)window pid:(pid_t)pid name:(NSString *)name menus:(BOOL)menus
{
    MBFocus *focus = [[MBFocus alloc] init];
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

static BOOL Is(NSArray<MBBarStep *> *plan, NSString *expected)
{
    NSString *got = [plan componentsJoinedByString:@", "];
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
                            browserWindow2 = 0x21, desktop = 0x40, dialog = 0x50,
                            gnustepWindow = 0x60, popup = 0x70;

        START_SET("a window comes forward");
        {
            FakeFacts *facts = [FakeFacts new];
            MBFocus *editorFocus = [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MBBarState showsEditor = MBBarStateWindowMenus(editorWindow, editor);

            MBFocus *own = [[MBFocus alloc] init];
            own.window = 0x99;
            own.isMenuWindow = YES;
            PASS(Is(MBBarPlanForFocus(showsEditor, own, facts), @""),
                 "a window of Menu itself leaves the bar as it is");
            PASS(Is(MBBarPlanForFocus(MBBarStateSystemMenuOnly(), editorFocus, facts),
                    @"ShowWindowMenus(0x10)"),
                 "a window with menus shows them");
            PASS(Is(MBBarPlanForFocus(showsEditor, editorFocus, facts), @""),
                 "the window shown already keeps its menus");
            MBFocus *second = [facts window:editorWindow2 pid:editor name:@"gedit" menus:YES];
            PASS(Is(MBBarPlanForFocus(showsEditor, second, facts), @"ShowWindowMenus(0x11)"),
                 "another window of the same program shows its own menus");

            MBFocus *unreadable = [facts window:gnustepWindow pid:gnustepApp name:@"Ink" menus:NO];
            unreadable.hasRegisteredMenus = YES;
            [facts.windowsWithMenus addObject:@(gnustepWindow)];
            PASS(Is(MBBarPlanForFocus(showsEditor, unreadable, facts), @"ShowSystemMenuOnly"),
                 "menus registered but not arrived: the previous program's go (Q032)");
            [facts.addedMenuWindows addObject:@(gnustepWindow)];
            PASS(Is(MBBarPlanForFocus(showsEditor, unreadable, facts), @"ShowAddedMenu(0x60)"),
                 "and the added menu stands in for them where Menu adds one");
        }
        END_SET("a window comes forward");

        START_SET("a window whose menus are not there");
        {
            FakeFacts *facts = [FakeFacts new];
            [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MBBarState showsEditor = MBBarStateWindowMenus(editorWindow, editor);
            MBFocus *browserFocus = [facts window:browserWindow pid:browser name:@"Firefox" menus:NO];
            [facts.addedMenuWindows addObject:@(browserWindow)];

            PASS(Is(MBBarPlanForFocus(showsEditor, browserFocus, facts), @"ShowAddedMenu(0x20)"),
                 "another program's window without menus: its name and Quit at once, in one step");
            MBFocus *gnustepFocus = [facts window:gnustepWindow pid:gnustepApp name:@"Ink" menus:NO];
            PASS(Is(MBBarPlanForFocus(showsEditor, gnustepFocus, facts), @"ShowSystemMenuOnly"),
                 "a program Menu adds no menu for gets the system menu alone");
            MBFocus *sameProgram = [facts window:editorWindow2 pid:editor name:@"gedit" menus:NO];
            PASS(Is(MBBarPlanForFocus(showsEditor, sameProgram, facts), @""),
                 "a window of the program whose menus are shown keeps them until its own come");
            MBFocus *nameless = [[MBFocus alloc] init];
            nameless.window = popup;
            PASS(Is(MBBarPlanForFocus(showsEditor, nameless, facts), @""),
                 "a window that says nothing about itself keeps the menus on show (Q030)");

            MBBarState showsAdded = MBBarStateAddedMenu(browserWindow, browser);
            PASS(Is(MBBarPlanForFocus(showsAdded, browserFocus, facts), @""),
                 "focus again on the window shown changes nothing");
            MBFocus *browserFocus2 = [facts window:browserWindow2 pid:browser name:@"Firefox" menus:NO];
            [facts.addedMenuWindows addObject:@(browserWindow2)];
            PASS(Is(MBBarPlanForFocus(showsAdded, browserFocus2, facts), @"ShowAddedMenu(0x21)"),
                 "another window of a program with the added menu gets the added menu for itself");

            [facts.windowsWithMenus addObject:@(browserWindow)];
            [facts.readableWindowMenus addObject:@(browserWindow)];
            browserFocus.hasRegisteredMenus = YES;
            PASS(Is(MBBarPlanForFocus(showsAdded, browserFocus, facts), @"ShowWindowMenus(0x20)"),
                 "the program's own menus replace the menu Menu added");
        }
        END_SET("a window whose menus are not there");

        START_SET("the desktop and programs without windows");
        {
            FakeFacts *facts = [FakeFacts new];
            MBFocus *desktopFocus = [facts window:desktop pid:workspace name:@"Workspace" menus:YES];
            desktopFocus.isDesktop = YES;
            [facts.showableApplicationMenus addObject:@(terminal)];
            [facts.applicationsWithMenus addObject:@(terminal)];

            facts.frontmost = terminal;
            PASS(Is(MBBarPlanForFocus(MBBarStateSystemMenuOnly(), desktopFocus, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "the desktop focused after the last window closed shows the program still in front");
            facts.frontmost = workspace;
            PASS(Is(MBBarPlanForFocus(MBBarStateApplicationMenus(terminal), desktopFocus, facts),
                    @"ShowWindowMenus(0x40)"),
                 "a click on the desktop shows the desktop's menus");
            MBFocus *bareDesktop = [facts window:0x41 pid:0 name:nil menus:NO];
            bareDesktop.isDesktop = YES;
            facts.frontmost = 0;
            PASS(Is(MBBarPlanForFocus(MBBarStateWindowMenus(editorWindow, editor), bareDesktop, facts),
                    @"ShowSystemMenuOnly"),
                 "a desktop without menus shows the system menu alone");
            facts.frontmost = terminal;
            PASS(Is(MBBarPlanForFocus(MBBarStateSystemMenuOnly(), bareDesktop, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "a desktop that names no program shows the program in front");
            MBFocus *terminalHelper = [facts window:0x80 pid:terminal name:@"Terminal" menus:NO];
            PASS(Is(MBBarPlanForFocus(MBBarStateSystemMenuOnly(), terminalHelper, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "a window without menus of a program with menus of its own shows those");
        }
        END_SET("the desktop and programs without windows");

        START_SET("dialogs and windows used again");
        {
            FakeFacts *facts = [FakeFacts new];
            MBFocus *editorFocus = [facts window:editorWindow pid:editor name:@"gedit" menus:YES];
            MBBarState showsEditor = MBBarStateWindowMenus(editorWindow, editor);

            MBFocus *ownDialog = [facts window:dialog pid:editor name:@"gedit" menus:NO];
            ownDialog.isDialog = YES;
            PASS(Is(MBBarPlanForFocus(showsEditor, ownDialog, facts), @""),
                 "a dialog of the program shown keeps its window's menus");
            [facts.addedMenuWindows addObject:@(dialog)];
            PASS(Is(MBBarPlanForFocus(MBBarStateAddedMenu(editorWindow2, editor), ownDialog, facts),
                    @""),
                 "and its window's added menu");

            [facts window:browserWindow pid:browser name:@"GIMP" menus:YES];
            MBFocus *ownerFocus = [facts.focuses objectForKey:@(browserWindow)];
            MBFocus *otherDialog = [facts window:0x51 pid:browser name:@"GIMP" menus:NO];
            otherDialog.isDialog = YES;
            [facts.dialogOwners setObject:ownerFocus forKey:@(0x51)];
            PASS(Is(MBBarPlanForFocus(showsEditor, otherDialog, facts), @"ShowWindowMenus(0x20)"),
                 "a dialog without menus of another program shows its window's menus");

            [facts.owners setObject:@(0) forKey:@(editorWindow)];
            [facts.matchingWindows addObject:@(editorWindow)];
            PASS(Is(MBBarPlanForFocus(showsEditor, editorFocus, facts), @""),
                 "a window that names no program keeps menus that look the same");
            [facts.matchingWindows removeObject:@(editorWindow)];
            PASS(Is(MBBarPlanForFocus(showsEditor, editorFocus, facts), @"ShowWindowMenus(0x10)"),
                 "and is shown again when they changed");

            /* The editor quit and a new program got its window id. */
            [facts.windowsWithMenus removeObject:@(editorWindow)];
            [facts.readableWindowMenus removeObject:@(editorWindow)];
            [facts.owners setObject:@(browser) forKey:@(editorWindow)];
            MBFocus *reused = [facts.focuses objectForKey:@(editorWindow)];
            reused.pid = browser;
            reused.hasRegisteredMenus = NO;
            PASS(Is(MBBarPlanForFocus(showsEditor, reused, facts), @"ShowSystemMenuOnly"),
                 "a window id taken over by another program drops the old program's menus");
            [facts.addedMenuWindows addObject:@(editorWindow)];
            PASS(Is(MBBarPlanForFocus(showsEditor, reused, facts), @"ShowAddedMenu(0x10)"),
                 "and shows the new program's added menu where Menu adds one");
            [facts.owners setObject:@(editor) forKey:@(editorWindow)];
            reused.pid = editor;
            PASS(Is(MBBarPlanForFocus(showsEditor, reused, facts), @""),
                 "the same program's window keeps its menus while they are being replaced");
        }
        END_SET("dialogs and windows used again");

        START_SET("no active window");
        {
            FakeFacts *facts = [FakeFacts new];
            MBBarState showsEditor = MBBarStateWindowMenus(editorWindow, editor);
            facts.activeNow = editorWindow2;
            PASS(Is(MBBarPlanForNoActiveWindow(showsEditor, facts), @"FollowWindow(0x11)"),
                 "a stale report of no active window follows the active window instead");
            facts.activeNow = 0;
            PASS(Is(MBBarPlanForNoActiveWindow(showsEditor, facts), @""),
                 "the menus on show stay while a program juggles its windows (Q033)");
            PASS(Is(MBBarPlanForNoActiveWindow(MBBarStateAddedMenu(browserWindow, browser), facts), @""),
                 "and so does the added menu");
            PASS(Is(MBBarPlanForNoActiveWindow(MBBarStateNothing(), facts), @"ShowSystemMenuOnly"),
                 "with nothing on show the system menu comes");
            [facts.showableApplicationMenus addObject:@(terminal)];
            [facts.applicationsWithMenus addObject:@(terminal)];
            facts.frontmost = terminal;
            PASS(Is(MBBarPlanForNoActiveWindow(showsEditor, facts), @"ShowApplicationMenus(pid 300)"),
                 "a program in front without windows shows its menus");
            [facts.showableApplicationMenus removeObject:@(terminal)];
            [facts.applicationsWithMenus removeObject:@(terminal)];
            facts.keyboard = desktop;
            PASS(Is(MBBarPlanForNoActiveWindow(MBBarStateApplicationMenus(terminal), facts),
                    @"FollowWindow(0x40)"),
                 "when the program shown without windows quits the window with the keyboard is followed");
            facts.keyboard = 0;
            PASS(Is(MBBarPlanForNoActiveWindow(MBBarStateApplicationMenus(terminal), facts),
                    @"ShowSystemMenuOnly"),
                 "or the system menu alone comes");
        }
        END_SET("no active window");

        START_SET("a shown window that goes away");
        {
            FakeFacts *facts = [FakeFacts new];
            MBBarState showsAdded = MBBarStateAddedMenu(browserWindow, browser);
            PASS(Is(MBBarPlanForWindowGone(showsAdded, browserWindow, facts), @"ShowSystemMenuOnly"),
                 "the shown window destroyed: its menu goes at once (Q042)");
            PASS(Is(MBBarPlanForWindowGone(showsAdded, editorWindow, facts), @""),
                 "another window going away changes nothing");
            PASS(Is(MBBarPlanForWindowGone(MBBarStateSystemMenuOnly(), browserWindow, facts), @""),
                 "nothing shown for a window: nothing to take away");
            facts.activeNow = editorWindow;
            PASS(Is(MBBarPlanForWindowGone(showsAdded, browserWindow, facts), @"FollowWindow(0x10)"),
                 "another window active already is followed");
            facts.activeNow = browserWindow;
            [facts.showableApplicationMenus addObject:@(terminal)];
            facts.frontmost = terminal;
            PASS(Is(MBBarPlanForWindowGone(showsAdded, browserWindow, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "a program in front without windows shows its menus");
        }
        END_SET("a shown window that goes away");

        START_SET("a window registers its menus");
        {
            FakeFacts *facts = [FakeFacts new];
            [facts window:browserWindow pid:browser name:@"Firefox" menus:YES];
            MBBarState showsAdded = MBBarStateAddedMenu(browserWindow, browser);
            PASS(Is(MBBarPlanForRegisteredWindow(showsAdded, browserWindow, browserWindow, facts),
                    @"ShowWindowMenus(0x20)"),
                 "the active window's pushed menus are shown at once (Q114)");
            PASS(Is(MBBarPlanForRegisteredWindow(showsAdded, browserWindow, editorWindow, facts), @""),
                 "a window no longer in front changes nothing");
            PASS(Is(MBBarPlanForRegisteredWindow(MBBarStateSystemMenuOnly(), 0, 0, facts), @""),
                 "a registration for no window changes nothing");
        }
        END_SET("a window registers its menus");

        START_SET("a program tells Menu about its menus");
        {
            FakeFacts *facts = [FakeFacts new];
            facts.frontmost = terminal;
            facts.activeNow = 0;
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateApplicationMenus(terminal), terminal, facts),
                    @"ShowApplicationMenus(pid 300)"),
                 "the menus on show are put up again when they change");
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateWindowMenus(desktop, workspace), terminal, facts),
                    @"FollowWindow"),
                 "the program in front gets its menus shown when they come after it (Q040)");
            facts.activeNow = editorWindow;
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateSystemMenuOnly(), terminal, facts),
                    @"FollowWindow(0x10)"),
                 "the active window is looked at again");
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateWindowMenus(0x81, terminal), terminal, facts), @""),
                 "a window of the program on show keeps its menus");
            facts.frontmost = editor;
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateWindowMenus(editorWindow, editor), terminal, facts),
                    @""),
                 "a program going inactive sends its menus without changing the bar");
            PASS(Is(MBBarPlanForApplicationMenus(MBBarStateSystemMenuOnly(), 0, facts), @""),
                 "a program that does not say who it is changes nothing");
        }
        END_SET("a program tells Menu about its menus");

        START_SET("the end of a menu's tracking");
        {
            NSObject *bar = [[NSObject alloc] init];
            NSObject *other = [[NSObject alloc] init];
            PASS(MBBarTrackingEndsWith(bar, bar, YES) && MBBarTrackingEndsWith(bar, bar, NO),
                 "the bar's own menu ends the bar's tracking");
            PASS(MBBarTrackingEndsWith(nil, bar, YES),
                 "a bar menu put away while tracked, which GNUstep no longer names, ends it too");
            PASS(!MBBarTrackingEndsWith(nil, bar, NO),
                 "a nameless end while the bar is not tracked is someone else's");
            PASS(!MBBarTrackingEndsWith(other, bar, YES),
                 "another menu (the search results, a status item's) does not end it");
        }
        END_SET("the end of a menu's tracking");

        START_SET("windows gone (S39)");
        {
            MBGoneWindows *gone = [[[MBGoneWindows alloc] init] autorelease];
            PASS(![gone isGone:0x51] && ![gone hold:@"early" forWindow:0x51],
                 "a window never reported gone takes its registrations at once");
            [gone windowGone:0x51];
            PASS([gone isGone:0x51], "a window reported gone is remembered");
            PASS([gone hold:@"late" forWindow:0x51],
                 "a registration arriving after the window was reported gone is refused");
            PASS_EQUAL([gone heldForWindow:0x51], @"late", "and held, never shown");
            PASS([gone hold:@"later" forWindow:0x51]
                     && [[gone heldForWindow:0x51] isEqual:@"later"],
                 "a newer one replaces it");
            PASS([gone windowAlive:0x52] == nil && [gone isGone:0x51],
                 "a focus report naming another window changes nothing");
            PASS_EQUAL([gone windowAlive:0x51], @"later",
                       "a focus report naming it alive accepts the held one");
            PASS(![gone isGone:0x51] && ![gone hold:@"again" forWindow:0x51],
                 "and its registrations are taken at once again");
            PASS([gone windowAlive:0x51] == nil, "alive twice hands nothing over twice");

            [gone windowGone:0x53];
            [gone hold:@"old" forWindow:0x53];
            [gone windowGone:0x53];
            PASS([gone heldForWindow:0x53] == nil,
                 "gone again: what was held for the old window goes");
            [gone hold:@"dropped" forWindow:0x53];
            [gone dropHeldForWindow:0x53];
            PASS([gone heldForWindow:0x53] == nil && [gone isGone:0x53],
                 "an unregister drops the held one, the window stays gone");
            [gone hold:@"client-a" forWindow:0x53];
            [gone windowGone:0x54];
            [gone hold:@"client-b" forWindow:0x54];
            [gone dropHeldPassingTest:^BOOL(id value) {
                return [value isEqual:@"client-a"];
            }];
            PASS([gone heldForWindow:0x53] == nil
                     && [[gone heldForWindow:0x54] isEqual:@"client-b"],
                 "a client that died loses only its own held registrations");
            PASS([gone windowAlive:0x53] == nil && ![gone isGone:0x53],
                 "alive with nothing held: nothing to show, the mark goes");

            [gone windowGone:0];
            PASS(![gone isGone:0], "window 0 is no window");
            for (unsigned long w = 1; w <= MBGoneWindowsLimit; w++) {
                [gone windowGone:0x1000 + w];
            }
            PASS(![gone isGone:0x54] && [gone heldForWindow:0x54] == nil
                     && [gone isGone:0x1001] && [gone isGone:0x1000 + MBGoneWindowsLimit],
                 "past the bound the oldest are forgotten, the newest kept");
        }
        END_SET("windows gone (S39)");

        START_SET("states");
        {
            PASS(MBBarStateShowsWindow(MBBarStateWindowMenus(1, 2))
                     && MBBarStateShowsWindow(MBBarStateAddedMenu(1, 2))
                     && !MBBarStateShowsWindow(MBBarStateApplicationMenus(2))
                     && !MBBarStateShowsWindow(MBBarStateSystemMenuOnly())
                     && !MBBarStateShowsWindow(MBBarStateNothing()),
                 "only window menus and the added menu belong to a window");
            PASS(MBBarStateApplicationMenus(7).window == 0 && MBBarStateSystemMenuOnly().pid == 0,
                 "states without a window or program carry none");
            PASS_EQUAL(MBBarStateProperties(MBBarStateNothing()),
                       (@{@"shows": @"nothing", @"window": @0, @"pid": @0}),
                       "nothing shown yet");
            PASS_EQUAL([MBBarStateProperties(MBBarStateSystemMenuOnly()) objectForKey:@"shows"],
                       @"systemMenuOnly", "the system menu alone");
            PASS_EQUAL(MBBarStateProperties(MBBarStateWindowMenus(0x2a00007, 4711)),
                       (@{@"shows": @"windowMenus", @"window": @(0x2a00007), @"pid": @4711}),
                       "a window's menus name the window and its program");
            PASS_EQUAL([MBBarStateProperties(MBBarStateAddedMenu(0x31, 9)) objectForKey:@"shows"],
                       @"addedMenu", "the added menu");
            PASS_EQUAL(MBBarStateProperties(MBBarStateApplicationMenus(321)),
                       (@{@"shows": @"applicationMenus", @"window": @0, @"pid": @321}),
                       "a windowless program's menus name only the program");
        }
        END_SET("states");
    }
    return 0;
}
