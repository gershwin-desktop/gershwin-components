/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Where a GTK application exports the action a menu item of its menu model
 * names, and under which name.  The model says "app.new" or "win.close", but
 * GTK exports a GApplication's actions on the application's object path
 * (_GTK_APPLICATION_OBJECT_PATH) and a GtkApplicationWindow's on the
 * window's (_GTK_WINDOW_OBJECT_PATH), both without the prefix; the menu
 * path (_GTK_MENUBAR_OBJECT_PATH) has no org.gtk.Actions of its own except
 * for appmenu-gtk-module's "unity." actions.  A menu item chosen with the
 * mouse and one chosen with its shortcut must reach the same action, so
 * both ask here.  Foundation only, so the rules are tested without GTK.
 *
 * applicationPath and windowPath may be nil when the window does not have
 * them (an app that exports its menus through appmenu-gtk-module). */
void GTKActionTargetResolve(NSString *action,
                            NSString *menuPath,
                            NSString *applicationPath,
                            NSString *windowPath,
                            NSString **nameOut,
                            NSString **pathOut);

/* An item's "target" is the parameter its action is activated with, and what
 * tells the items of a radio group apart.  Name and target travel as one
 * string, in GTK's own notation ("win.align::left", "win.zoom(2)"), so that
 * whatever carries an action's name (an item, a registered shortcut) carries
 * its target too.  A target that is neither a string, a boolean nor an
 * integer has no such notation here and is left out. */
NSString *GTKActionNameWithTarget(NSString *action, id target);

/* The reverse; targetOut is nil for an action without a target. */
void GTKActionSplitTarget(NSString *actionWithTarget, NSString **actionOut, id *targetOut);

/* The reply of org.gtk.Actions.DescribeAll as one dictionary: action name ->
 * its description, an array of enabled, parameter type and state (an array
 * that is empty for an action without state). */
NSDictionary *GTKActionDescriptions(id reply);

/* What GTK shows for an item with this action: an action the program does
 * not have (description nil) is disabled; an item with a target is on when
 * the state equals the target, one without when the state is true. */
BOOL GTKActionItemIsEnabled(NSArray *description);
BOOL GTKActionItemIsOn(NSArray *description, id target);
