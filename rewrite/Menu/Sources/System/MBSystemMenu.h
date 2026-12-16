/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* The system menu at the bar's left, as a menu model value: Search, About
 * This Computer, the installed applications, the preference panes, Force
 * Quit and the power commands, with the old Menu's titles and keys.  The
 * item tokens are dictionaries: {"command": name} for a command, {"open":
 * path} for an application or a folder, {"pane": name} for a preference
 * pane.  Built from the folders when Menu starts and again only when an
 * applications folder changed. */

/* The title of the bar item that opens the system menu. */
extern NSString *const MBSystemMenuTitle;

/* The applications under the given roots (most important last), as the
   tree the Applications submenu shows: subfolders as submenus, mixed with
   the applications in alphabetical order; one entry per bundle identifier
   or name, the most important root winning.  Never raises: an unreadable
   folder is left out (Q012). */
NSArray *MBSystemMenuApplicationItems(NSArray *roots);

/* The preference panes in the Bundles folders of the given Library
   folders, by their labels, the first of a label winning. */
NSArray *MBSystemMenuPreferencePaneItems(NSArray *libraryFolders);

/* The whole system menu for this user, kept between calls; read again when
   one of the applications folders changed. */
MBMenuNode *MBSystemMenuCurrent(void);
