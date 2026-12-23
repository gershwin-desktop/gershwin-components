/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* The menus a GTK program exports over org.gtk.Menus, as the bus delivers
 * them, and the actions behind them from org.gtk.Actions.  Pure: no bus.
 *
 * The program numbers its menus (group, menu); items refer to others by
 * these numbers, as a submenu or as a section shown in line.  A group is
 * only delivered, and its changes only announced, once it was asked for.
 * Whatever a program sends that is malformed is left out, and menus that
 * contain themselves end there (Q179). */
@interface MBGMenuModel : NSObject

/* path: the object the menus are exported on; application and window: the
   objects with the "app." and "win." actions, may be nil. */
- (instancetype)initWithPath:(NSString *)path application:(NSString *)application
                      window:(NSString *)window;

/* The groups to ask for next: group 0 and those the menus known so far
   refer to, each named once, in order. */
- (NSArray *)takeGroupsToAsk;
/* Every group asked for so far. */
@property (nonatomic, readonly, copy) NSArray *askedGroups;

/* The answer to Start: [[group, menu, items], ...]. */
- (void)addMenus:(id)menus;
/* The signal org.gtk.Menus.Changed: [[group, menu, position, removed,
   added], ...]. */
- (void)applyMenuChanges:(id)changes;

/* The objects whose actions the menus may name. */
@property (nonatomic, readonly, copy) NSArray *actionPaths;
/* The answer to DescribeAll of the object at path: {name: [enabled,
   parameter type, [state]]}. */
- (void)setActions:(id)descriptions ofPath:(NSString *)path;
/* The arguments of the signal org.gtk.Actions.Changed of that object:
   [removed names, {name: enabled}, {name: state}, {name: description}]. */
- (void)applyActionChanges:(NSArray *)arguments ofPath:(NSString *)path;

/* The menus as one root without a title, nil when there are none.  Items
   carry the token {"gtk": YES, "path", "action", "parameter": signature,
   "target"} (the last two only with a target), submenus {"gtk": YES,
   "menu": [group, menu], "opens": {"path", "action"}} (the last only when
   the program wants to hear when it is open). */
- (MBMenuNode *)root;

@end
