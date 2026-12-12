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
