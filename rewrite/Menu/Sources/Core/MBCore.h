/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "MBBarState.h"

@class MBFocusReport;
@class MBMenuNode;
@class MBCore;

@protocol MBCoreDelegate <NSObject>
/* Put these top-level menus on the bar (the system menu first); title is
   the bar menu's own title (the program's name for its main menu, or
   ""). */
- (void)core:(MBCore *)core showMenus:(NSArray *)nodes title:(NSString *)title;
/* The menus shown changed only in enabled and check states: these values
   have the shape of the shown ones (Q005, Q127). */
- (void)core:(MBCore *)core patchMenus:(NSArray *)nodes;
/* Ask the program pid for the menus of window (once per window). */
- (void)core:(MBCore *)core requestMenuForWindow:(unsigned long)window pid:(pid_t)pid;
/* The programs with menus of their own changed (sorted pids), for the
   window manager's switcher (_MENU_APPLICATIONS, Q115). */
- (void)core:(MBCore *)core applicationsWithMenus:(NSArray *)pids;
@end

/* The main thread's side of the bar (ARCHITECTURE.md section 1): focus
 * reports and the sources' registrations come in, the bar state decides
 * (MBBarState), and the menus to show go out to the delegate.  Events are
 * handled one at a time and a plan's steps run after the decision, so
 * nothing re-enters (Q019).  While a menu of the bar is open its structure
 * is not replaced; the last menus decided are shown when tracking ends
 * (Q007, Q219), while state changes are patched in at once. */
@interface MBCore : NSObject

@property (nonatomic, weak) id<MBCoreDelegate> delegate;
/* Whether a window is one of Menu's own (Q023); asked on the main
   thread. */
@property (nonatomic, copy) BOOL (^isOwnWindow)(unsigned long window);
/* The system menu to put first; asked each time menus are shown. */
@property (nonatomic, copy) MBMenuNode *(^systemMenu)(void);
/* Names the program of a window record for the added menu. */
@property (nonatomic, copy) NSString *(^nameForRecord)(NSDictionary *record);
/* Whether a program still runs (MenuProcessIsAlive; the tests replace
   it). */
@property (nonatomic, copy) BOOL (^processIsAlive)(pid_t pid);

@property (nonatomic, readonly) MBBarState state;
/* The program name the bar shows for window and application menus, ""
   otherwise (the inspector's "applicationName"). */
@property (nonatomic, readonly, copy) NSString *applicationName;
/* The record of the window the added menu is for, nil otherwise. */
@property (nonatomic, readonly, copy) NSDictionary *addedMenuRecord;
/* The source of the program's menus on the bar ("gnustep",
   "toolkitModule", "dbusmenu"), nil while only Menu's own menus show. */
@property (nonatomic, readonly, copy) NSString *shownSource;

/* Puts the system menu on the bar (Q425): the state before the first
   focus report. */
- (void)start;

- (void)handleFocusReport:(MBFocusReport *)report;
- (void)handleWindowGone:(unsigned long)window;

/* The bar's menu began or ended tracking (endedMenu is the menu GNUstep
   names, maybe nil; barMenu the bar's own). */
- (void)barMenuBeganTracking;
/* A press on the bar is about to open a menu: the system menu is asked
   again and, when it changed (the Menu Items folder got an entry), shown
   before the press is tracked, never after (Q444, Q219). */
- (void)systemMenuMayHaveChanged;
/* What submenu of the bar shows by now, its program having filled it as it
   opened: the children of the one at the same place in the newest menus,
   those held while a menu is open included; nil when there is none. */
- (NSArray *)currentChildrenOf:(MBMenuNode *)submenu;
- (void)menuEndedTracking:(id)endedMenu barMenu:(id)barMenu;

#pragma mark Registrations of the sources

/* A program's menus (one root, MBNormalizeProgramMenu's input) for window,
   or for the program pid itself when window is 0 (one per program, Q115).
   A registration is keyed by window and client, so another client's push
   replaces a reused window id's old menus (Q006, Q111); a "dbusmenu"
   registration never replaces another source's for the same window
   (Q100).  What shows is MBNormalizeMenuForBar of it for the window's
   record. */
- (void)registerMenu:(MBMenuNode *)root forWindow:(unsigned long)window
              client:(NSString *)client pid:(pid_t)pid source:(NSString *)source;
/* Changes the menus client registered for window (0: for pid) with
   change, as a state push or a validation answer does. */
- (void)changeMenuOfWindow:(unsigned long)window client:(NSString *)client pid:(pid_t)pid
                      with:(MBMenuNode *(^)(MBMenuNode *menu))change;
/* A late unregister of another client is ignored (Q111). */
- (void)unregisterWindow:(unsigned long)window client:(NSString *)client pid:(pid_t)pid;
/* The client's connection died: every registration of it goes (Q110). */
- (void)forgetClient:(NSString *)client;

/* The client and window (0: the program's own menus) of the menus shown,
   nil when the bar shows none of a program's. */
- (NSString *)shownClient:(unsigned long *)window;
/* The client an item of the shown menus goes back to: the one that
   registered the menus now, which may be a new instance of the program
   that pushed the item's value. */
- (NSString *)clientForWindow:(unsigned long)window;

/* The added application menu for a window record: named after the
   program, with Quit (Command-Q when MenuQuitAddedQuitTakesKey says so). */
+ (MBMenuNode *)addedMenuForRecord:(NSDictionary *)record name:(NSString *)name;

@end
