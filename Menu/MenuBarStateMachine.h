/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <sys/types.h>

/* What the menu bar shows, and how it changes when the active window
 * changes, a program's menus arrive or never come.
 *
 * The bar is always in exactly one MenuBarState.  Events (a window became
 * active, there is no active window, one more wait for a window's menus
 * passed, a window registered its menus, the desktop is looked for at
 * start) are turned into a plan: the ordered steps that take the bar to
 * its next state.  The functions here only decide; they ask what they need
 * to know through MenuBarFacts and change nothing, so every rule can be
 * checked without X, D-Bus or a running program.  AppMenuWidget gathers
 * the facts and carries out the steps. */

typedef NS_ENUM(NSInteger, MenuBarShows) {
    /* Before the first menu is put up. */
    MenuBarShowsNothing = 0,
    /* The system menu alone: no program is in front, or it has no menus. */
    MenuBarShowsSystemMenuOnly,
    /* The menus of a window (and of its program). */
    MenuBarShowsWindowMenus,
    /* The application menu Menu adds, with Quit, for a window whose
       program has no menus, or whose menus have not arrived yet. */
    MenuBarShowsAddedMenu,
    /* The menus of a program without a window in front (Terminal after
       its last window closed). */
    MenuBarShowsApplicationMenus
};

typedef struct {
    MenuBarShows shows;
    /* The window whose menus are shown: set for WindowMenus and
       AddedMenu, 0 otherwise. */
    unsigned long window;
    /* The program shown: for WindowMenus and AddedMenu the window's owner
       (0 when the window does not say), for ApplicationMenus the program
       itself; 0 otherwise. */
    pid_t pid;
} MenuBarState;

MenuBarState MenuBarStateNothing(void);
MenuBarState MenuBarStateSystemMenuOnly(void);
MenuBarState MenuBarStateWindowMenus(unsigned long window, pid_t pid);
MenuBarState MenuBarStateAddedMenu(unsigned long window, pid_t pid);
MenuBarState MenuBarStateApplicationMenus(pid_t pid);

/* Whether the bar shows something of a window: its menus or the menu Menu
   adds for it. */
BOOL MenuBarStateShowsWindow(MenuBarState state);
BOOL MenuBarStatesEqual(MenuBarState a, MenuBarState b);
NSString *MenuBarStateDescription(MenuBarState state);
/* The state as a property list, for the inspector the A/B tests read:
   {"shows": "nothing" | "systemMenuOnly" | "windowMenus" | "addedMenu" |
   "applicationMenus", "window": n, "pid": n}.  The names are the contract
   both Menus keep, so they never change with the descriptions above. */
NSDictionary *MenuBarStateProperties(MenuBarState state);

/* Waiting for the menus of a window that has none yet: they often come a
   moment after the window.  window is 0 when nothing is awaited. */
typedef struct {
    unsigned long window;
    NSUInteger attempts;
} MenuBarAwait;

/* A window that became active, as far as it matters to the bar. */
@interface MenuBarFocus : NSObject
@property (nonatomic, assign) unsigned long window;
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, copy) NSString *applicationName;
@property (nonatomic, assign) BOOL isDialog;
@property (nonatomic, assign) BOOL isDesktop;
/* One of Menu's own windows. */
@property (nonatomic, assign) BOOL isMenuWindow;
/* The window's program has told Menu about the window's menus. */
@property (nonatomic, assign) BOOL hasRegisteredMenus;
@end

typedef NS_ENUM(NSInteger, MenuBarStepKind) {
    /* Put up the system menu alone; releases the shortcuts and the Quit key
       taken for the program shown before, and stops waiting. */
    MenuBarStepShowSystemMenuOnly,
    /* Put up the menus of window, named name. */
    MenuBarStepShowWindowMenus,
    /* Put up the menu Menu adds for window. */
    MenuBarStepShowAddedMenu,
    /* Put up the menus of the program pid, which has no window in front. */
    MenuBarStepShowApplicationMenus,
    /* Command-Q quits window's program while its menus are awaited (Menu
       adds no menu for it, so the key is all it gets meanwhile). */
    MenuBarStepTakeQuitKeyWhileAwaiting,
    /* Start waiting for the menus of window. */
    MenuBarStepStartAwaiting,
    /* Wait once more. */
    MenuBarStepContinueAwaiting,
    MenuBarStepStopAwaiting,
    /* window got no menus in the whole wait; do not wait for it again
       soon. */
    MenuBarStepRememberWindowWithoutMenus,
    /* Give back the Quit key taken while the menus were awaited. */
    MenuBarStepReleaseQuitKey,
    /* Handle window as the active one, after the short pause that lets a
       burst of focus changes settle. */
    MenuBarStepFollowWindow
};

@interface MenuBarStep : NSObject
@property (nonatomic, readonly) MenuBarStepKind kind;
@property (nonatomic, readonly) unsigned long window;
@property (nonatomic, readonly) pid_t pid;
@property (nonatomic, readonly, copy) NSString *name;
+ (instancetype)stepWithKind:(MenuBarStepKind)kind;
+ (instancetype)stepWithKind:(MenuBarStepKind)kind window:(unsigned long)window;
+ (instancetype)stepWithKind:(MenuBarStepKind)kind pid:(pid_t)pid;
+ (instancetype)stepWithKind:(MenuBarStepKind)kind window:(unsigned long)window
                        name:(NSString *)name;
@end

/* What the plans need to know.  Asked only when a rule needs the answer,
   since some answers cost a round trip to the X server or a program. */
@protocol MenuBarFacts <NSObject>
/* The program the window manager says is in front (_ACTIVE_APPLICATION). */
- (pid_t)frontmostApplicationPID;
/* pid has told Menu about menus that are not a mere placeholder. */
- (BOOL)canShowApplicationMenusOfPID:(pid_t)pid;
/* pid has told Menu about application menus at all. */
- (BOOL)applicationHasMenus:(pid_t)pid;
/* The program of window has told Menu about the window's menus. */
- (BOOL)windowHasMenus:(unsigned long)window;
/* The menus of window can be fetched and are not a mere placeholder. */
- (BOOL)canShowMenusOfWindow:(unsigned long)window;
/* The program that owns window now, 0 when the window does not say. */
- (pid_t)ownerOfWindow:(unsigned long)window;
/* The menus of window look the same as the menus on show. */
- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window;
/* Menu adds an application menu for window's program. */
- (BOOL)addsApplicationMenuForWindow:(unsigned long)window;
/* The window with menus that the dialog belongs to, of the same program,
   or nil. */
- (MenuBarFocus *)focusOfMenuOwnerOfDialog:(MenuBarFocus *)dialog;
/* window as a focus, nil when it is 0. */
- (MenuBarFocus *)focusOfWindow:(unsigned long)window;
/* window was waited for lately and got no menus. */
- (BOOL)windowRecentlyHadNoMenus:(unsigned long)window;
/* _NET_ACTIVE_WINDOW read now, 0 for none. */
- (unsigned long)activeWindowNow;
/* The window with the keyboard, 0 for none. */
- (unsigned long)keyboardWindow;
@end

/* A window became active. */
NSArray<MenuBarStep *> *MenuBarPlanForFocus(MenuBarState state, MenuBarAwait await,
                                            MenuBarFocus *focus,
                                            id<MenuBarFacts> facts);

/* The window manager reports no active window. */
NSArray<MenuBarStep *> *MenuBarPlanForNoActiveWindow(MenuBarState state,
                                                     id<MenuBarFacts> facts);

/* One more wait for the menus of await.window passed; await.attempts
   counts it.  activeWindow is the active window now. */
NSArray<MenuBarStep *> *MenuBarPlanForAwaitTick(MenuBarState state, MenuBarAwait await,
                                                unsigned long activeWindow,
                                                NSUInteger maxAttempts,
                                                id<MenuBarFacts> facts);

/* window told Menu about its menus. */
NSArray<MenuBarStep *> *MenuBarPlanForRegisteredWindow(MenuBarState state, MenuBarAwait await,
                                                       unsigned long window,
                                                       unsigned long activeWindow,
                                                       id<MenuBarFacts> facts);

/* The program pid told Menu about its application menus (it does so again
   whenever it goes inactive). */
NSArray<MenuBarStep *> *MenuBarPlanForApplicationMenus(MenuBarState state, pid_t pid,
                                                       id<MenuBarFacts> facts);

/* The window monitor reports the active window on two paths: every change
   (0 when there is none), and every change to a viewable window, so the
   bar follows a switch between programs at once.  Most reports repeat the
   window the bar has already been told of; this filter lets through those
   that can change what the bar shows. */
typedef struct {
    /* The window the bar was last told of, on either path. */
    unsigned long lastForwarded;
    /* A report of no active window came since: the window reported next
       may be the one a modal session gave back, whose menus need a look. */
    BOOL sawNoWindow;
} MenuBarActiveWindowFilter;

/* A report on the path of every change.  barShowsWindow: the bar shows the
   menus of window. */
BOOL MenuBarActiveWindowFilterPassesChange(MenuBarActiveWindowFilter *filter,
                                           unsigned long window, BOOL barShowsWindow);
/* A report on the path of viewable windows. */
BOOL MenuBarActiveWindowFilterPassesViewable(MenuBarActiveWindowFilter *filter,
                                             unsigned long window);

/* Whether a menu's end of tracking (endedMenu, as GNUstep names it) ends
   the tracking of the bar, whose menu is barMenu: the bar's own menu, or,
   while the bar is tracked, none - GNUstep names the menu of the view at
   the end, and a bar menu put away while it was tracked has none by then. */
BOOL MenuBarTrackingEndsWith(id endedMenu, id barMenu, BOOL barTracked);

/* At start the bar looks for the desktop's menus a few times, as Workspace
   may start after Menu. */
typedef NS_ENUM(NSInteger, MenuBarStartupDecision) {
    /* Something else is on show already, or the attempts are used up. */
    MenuBarStartupStop,
    MenuBarStartupTryAgain,
    /* Treat the desktop as the active window. */
    MenuBarStartupShowDesktop
};

MenuBarStartupDecision MenuBarStartupStepFor(MenuBarState state, NSUInteger attempt,
                                             NSUInteger maxAttempts,
                                             unsigned long desktopWindow,
                                             BOOL desktopHasMenus);
