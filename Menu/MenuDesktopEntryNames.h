/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The name of a program that is not in an application bundle, from its
 * desktop entry (the .desktop file the system's menus use), for the
 * application menu Menu adds.  Pure, so it is tested without the files;
 * MenuQuitController reads the directories. */

/* Name and StartupWMClass of the [Desktop Entry] group of a desktop entry,
   nil when it is no application or is hidden. */
NSDictionary *MenuDesktopEntryFields(NSString *text);

/* The entry of a window among entries (dictionaries with "file", the file
   name without .desktop, "Name" and maybe "StartupWMClass", in the order of
   the directories, the user's first): its StartupWMClass is the window's
   class or instance, else its file name is, or the last part of a file name
   written as a reverse domain name (org.gnome.gedit).  Compared without
   case, spaces, hyphens and underscores.  nil when none fits. */
NSDictionary *MenuDesktopEntryForWindow(NSString *instanceName, NSString *className,
                                        NSArray *entries);

/* The entry's name as short as a menu title is: the leading words that
   are the program's name ("Chromium" of "Chromium Web Browser" for class
   chromium), the initials when they are ("GIMP" of "GNU Image Manipulation
   Program" for gimp), without a trailing parenthesis ("Python" of "Python
   (v3.13)"); else the name as it is. */
NSString *MenuDesktopEntryShortName(NSString *name, NSArray *windowNames);

/* The directories desktop entries are in, the user's first:
   $XDG_DATA_HOME (~/.local/share) and $XDG_DATA_DIRS (/usr/local/share,
   /usr/share), each with "applications", and the Flatpak exports. */
NSArray *MenuDesktopEntryDirectories(NSDictionary *environment, NSString *home);
