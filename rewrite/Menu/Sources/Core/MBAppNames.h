/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <sys/types.h>

/* The names of programs (Module "App names").  The pure rules both Menus
 * share stay in ../../Menu (MenuQuitPolicy, MenuDesktopEntryNames) and are
 * compiled from there; this is the part that reads the files they decide
 * on, and the name of a window's program as the bar reports it.
 *
 * A window record is the dictionary the X thread reads (keys of
 * MenuQuitPolicy.h: "window", "pid", "machine", "class", "instance",
 * "transient", "deletable", "gnustep", "title", "executable"). */

/* The program's name as the bar reports it for a window (the old Menu's
   rule, Q062): a few classes by a table (GIMP, Inkscape, LibreOffice,
   System Preferences, TextEdit), else the class itself; without a class
   the title, its program part after the last " - " ("Notes - Editor":
   "Editor"), GIMP and System Preferences by their titles.  nil when the
   window says nothing. */
NSString *MBAppNameForWindow(NSString *className, NSString *title);

/* The name of a program without a window in front, as the old Menu
   reports it for its application menus: the process's command name,
   "Unknown" when it cannot be read. */
NSString *MBProcessName(pid_t pid);

@interface MBAppNames : NSObject

/* The user's application list and the system's desktop entry
   directories. */
+ (instancetype)sharedNames;

/* appListPath: make_services' list of applications (name.app -> path);
   directories: where desktop entries are, the user's first. */
- (instancetype)initWithAppListPath:(NSString *)appListPath
                desktopEntryDirectories:(NSArray *)directories;

/* The name of the added menu, as the Dock names the program (Q278): its
   installed bundle's, else its desktop entry's short name, else the tidied
   class, instance, executable or title part (Q276, Q277, Q279).  Each list
   is read again only when its files changed. */
- (NSString *)nameForRecord:(NSDictionary *)record;

/* Reads both lists now.  Menu's start calls it on a thread of its own, so
   the first window's name does not wait for the desktop entries (about
   20 ms, R1); this and nameForRecord: are safe from any thread. */
- (void)prepare;

@end
