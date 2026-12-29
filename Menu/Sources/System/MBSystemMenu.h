/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* The system menu at the bar's left, as a menu model value: Search, About
 * This Computer, the installed applications, the preference panes, Force
 * Quit and the power commands, with the titles and keys users know from
 * earlier releases (Q395-Q407).  The
 * item tokens are dictionaries: {"command": name} for a command, {"open":
 * path} for an application, a Menu Items entry or a folder, {"pane": name}
 * for a preference pane.  Its entries carry the path of their icon, read
 * when their submenu opens (Q073).  Built from the folders when Menu starts
 * and again only when an applications folder or the Menu Items folder
 * changed. */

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

/* The items of a folder inside ~/Library/Menu Items, read now: at most 100,
   hidden files and dead links left out, bundles as single entries, folders
   as submenus read when they open (token {"open": path, "folder": path});
   one disabled line where there is nothing.  The bar asks when such a
   submenu opens (Q444). */
NSArray *MBSystemMenuFolderItems(NSString *folder);

/* Whether path is a folder the file manager shows as a folder: a
   directory (followed through a link) that is no application or other
   bundle, which open as one item. */
BOOL MBSystemMenuIsPlainFolder(NSString *path);

/* The whole system menu for this user, kept between calls; read again when
   one of the applications folders changed. */
MBMenuNode *MBSystemMenuCurrent(void);

/* The same with another Menu Items folder (the tests' own). */
MBMenuNode *MBSystemMenuCurrentWithFolder(NSString *folder);
