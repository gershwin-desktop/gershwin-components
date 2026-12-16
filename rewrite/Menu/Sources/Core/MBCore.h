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
/* Put these top-level menus on the bar (the system menu first). */
- (void)core:(MBCore *)core showMenus:(NSArray *)nodes;
@end

/* The main thread's side of the bar (ARCHITECTURE.md section 1): focus
 * reports and other events come in, the bar state decides (MBBarState),
 * and the menus to show go out to the delegate.  Events are handled one at
 * a time and a plan's steps run after the decision, so nothing re-enters
 * (Q019).  While a menu of the bar is open nothing on the bar is replaced;
 * the last menus decided are shown when tracking ends (Q007, Q219). */
@interface MBCore : NSObject

@property (nonatomic, weak) id<MBCoreDelegate> delegate;
/* Whether a window is one of Menu's own (Q023); asked on the main
   thread. */
@property (nonatomic, copy) BOOL (^isOwnWindow)(unsigned long window);
/* The system menu to put first; asked each time menus are shown. */
@property (nonatomic, copy) MBMenuNode *(^systemMenu)(void);
/* Names the program of a window record for the added menu. */
@property (nonatomic, copy) NSString *(^nameForRecord)(NSDictionary *record);

@property (nonatomic, readonly) MBBarState state;
/* The program name the bar shows for window and application menus, ""
   otherwise (the inspector's "applicationName"). */
@property (nonatomic, readonly, copy) NSString *applicationName;
/* The record of the window the added menu is for, nil otherwise. */
@property (nonatomic, readonly, copy) NSDictionary *addedMenuRecord;

/* Puts the system menu on the bar (Q425): the state before the first
   focus report. */
- (void)start;

- (void)handleFocusReport:(MBFocusReport *)report;
- (void)handleWindowGone:(unsigned long)window;

/* The bar's menu began or ended tracking (endedMenu is the menu GNUstep
   names, maybe nil; barMenu the bar's own). */
- (void)barMenuBeganTracking;
- (void)menuEndedTracking:(id)endedMenu barMenu:(id)barMenu;

/* The added application menu for a window record: named after the
   program, with Quit (Command-Q when MenuQuitAddedQuitTakesKey says so). */
+ (MBMenuNode *)addedMenuForRecord:(NSDictionary *)record name:(NSString *)name;

@end
