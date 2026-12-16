/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <sys/types.h>

/* What the bar shows, and how that changes on each event (Q045).  Ported
 * from the old Menu's MenuBarStateMachine with the changes the QUIRKS
 * dispositions name: menus are pushed, so nothing waits for them (Q003,
 * Q004, Q037): a window whose menus are not there yet shows the added
 * menu at once and its menus replace it when they arrive; and a plan
 * holds at most one step that puts something on the bar, so a switch
 * builds one menu (Q047).  Pure: everything it needs to know is asked
 * through MBBarFacts, which the shell answers from facts gathered once
 * per event (Q017). */

typedef NS_ENUM(NSInteger, MBBarShows) {
    MBBarShowsNothing = 0,
    /* The system menu alone: no program in front, or one Menu adds no
       menu for. */
    MBBarShowsSystemMenuOnly,
    MBBarShowsWindowMenus,
    /* The application menu Menu adds, with Quit, for a window that has no
       menus (yet). */
    MBBarShowsAddedMenu,
    /* The menus of a program without a window in front. */
    MBBarShowsApplicationMenus
};

typedef struct {
    MBBarShows shows;
    /* Set for WindowMenus and AddedMenu. */
    unsigned long window;
    /* The window's program (0 when it does not say), or the windowless
       program. */
    pid_t pid;
} MBBarState;

MBBarState MBBarStateNothing(void);
MBBarState MBBarStateSystemMenuOnly(void);
MBBarState MBBarStateWindowMenus(unsigned long window, pid_t pid);
MBBarState MBBarStateAddedMenu(unsigned long window, pid_t pid);
MBBarState MBBarStateApplicationMenus(pid_t pid);
BOOL MBBarStateShowsWindow(MBBarState state);
BOOL MBBarStatesEqual(MBBarState a, MBBarState b);
/* {"shows": "nothing" | "systemMenuOnly" | "windowMenus" | "addedMenu" |
   "applicationMenus", "window": n, "pid": n}: the inspector's names, the
   same as the old Menu's. */
NSDictionary *MBBarStateProperties(MBBarState state);

/* A window that became active, as far as the bar cares. */
@interface MBFocus : NSObject
@property (nonatomic, assign) unsigned long window;
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, copy) NSString *applicationName;
@property (nonatomic, assign) BOOL isDialog;
@property (nonatomic, assign) BOOL isDesktop;
/* One of Menu's own windows (Q023). */
@property (nonatomic, assign) BOOL isMenuWindow;
/* A source registered menus for the window. */
@property (nonatomic, assign) BOOL hasRegisteredMenus;
@end

typedef NS_ENUM(NSInteger, MBBarStepKind) {
    MBBarStepShowSystemMenuOnly,
    MBBarStepShowWindowMenus,
    MBBarStepShowAddedMenu,
    MBBarStepShowApplicationMenus,
    /* Decide again for window as the active one. */
    MBBarStepFollowWindow
};

@interface MBBarStep : NSObject
@property (nonatomic, readonly) MBBarStepKind kind;
@property (nonatomic, readonly) unsigned long window;
@property (nonatomic, readonly) pid_t pid;
@property (nonatomic, readonly, copy) NSString *name;
+ (instancetype)stepWithKind:(MBBarStepKind)kind window:(unsigned long)window
                         pid:(pid_t)pid name:(NSString *)name;
@end

@protocol MBBarFacts <NSObject>
/* _ACTIVE_APPLICATION: the window manager's program in front. */
- (pid_t)frontmostApplicationPID;
/* pid pushed application menus that can be shown. */
- (BOOL)canShowApplicationMenusOfPID:(pid_t)pid;
- (BOOL)applicationHasMenus:(pid_t)pid;
/* A source registered menus for window. */
- (BOOL)windowHasMenus:(unsigned long)window;
/* The registered menus of window have arrived. */
- (BOOL)canShowMenusOfWindow:(unsigned long)window;
- (pid_t)ownerOfWindow:(unsigned long)window;
- (BOOL)shownMenusMatchMenusOfWindow:(unsigned long)window;
- (BOOL)addsApplicationMenuForWindow:(unsigned long)window;
/* The window with menus a dialog belongs to (same program), or nil. */
- (MBFocus *)focusOfMenuOwnerOfDialog:(MBFocus *)dialog;
- (MBFocus *)focusOfWindow:(unsigned long)window;
- (unsigned long)activeWindowNow;
/* The window with the keyboard, 0 for none (Q021). */
- (unsigned long)keyboardWindow;
@end

/* A window became active. */
NSArray<MBBarStep *> *MBBarPlanForFocus(MBBarState state, MBFocus *focus, id<MBBarFacts> facts);

/* The window manager names no active window (or one not on screen). */
NSArray<MBBarStep *> *MBBarPlanForNoActiveWindow(MBBarState state, id<MBBarFacts> facts);

/* The shown window went away (DestroyNotify, or unmapped while another
   is active; Q042). */
NSArray<MBBarStep *> *MBBarPlanForWindowGone(MBBarState state, unsigned long window,
                                             id<MBBarFacts> facts);

/* A source registered the menus of window (pushed, Q114). */
NSArray<MBBarStep *> *MBBarPlanForRegisteredWindow(MBBarState state, unsigned long window,
                                                   unsigned long activeWindow,
                                                   id<MBBarFacts> facts);

/* The program pid pushed its application menus (Q040). */
NSArray<MBBarStep *> *MBBarPlanForApplicationMenus(MBBarState state, pid_t pid,
                                                   id<MBBarFacts> facts);

/* The windows reported gone (DestroyNotify, or unmapped while another is
 * active), for the registrations of the sources (QUIRKS S39).  A
 * registration for one of them that arrives afterwards was sent before the
 * window went, or by a program that crashed meanwhile (the native push
 * gate holds a push up to 0.1 s): shown, it would put a dead window's menus
 * on the bar with nothing left to take them away.  So it is held, never
 * shown, until a focus report names the window alive again (an unmapped
 * window mapped again, or an id the X server gave to a new window); then
 * the last one held counts, since a source that keeps its own record of a
 * window (DBusMenu) does not send it again.  At most MBGoneWindowsLimit
 * windows are remembered; past that the oldest are forgotten. */
extern const NSUInteger MBGoneWindowsLimit;

@interface MBGoneWindows : NSObject
- (void)windowGone:(unsigned long)window;
- (BOOL)isGone:(unsigned long)window;
/* Holds value (a registration) for window when it is gone and says YES;
   NO when it is not gone, so the caller uses value at once. */
- (BOOL)hold:(id)value forWindow:(unsigned long)window;
/* What is held for window, nil for nothing. */
- (id)heldForWindow:(unsigned long)window;
/* Drops what is held for window, the gone mark stays. */
- (void)dropHeldForWindow:(unsigned long)window;
/* Drops every held value test says YES to (the registrations of a client
   whose connection died). */
- (void)dropHeldPassingTest:(BOOL (^)(id value))test;
/* A focus report named window: the mark goes, and what was held for it
   is returned (nil for nothing). */
- (id)windowAlive:(unsigned long)window;
@end

/* Whether the end of a menu's tracking (endedMenu, as GNUstep names it)
   ends the bar's: GNUstep names no menu for one put away while tracked
   (Q001). */
BOOL MBBarTrackingEndsWith(id endedMenu, id barMenu, BOOL barTracked);
