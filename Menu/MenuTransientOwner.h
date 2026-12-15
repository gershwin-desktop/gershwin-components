/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>

/* A dialog of a program with menus (the Welcome dialog of GIMP, a file
 * chooser) usually has no menus of its own.  While it is in front the bar
 * shows the menus of the window it belongs to, so the program's menus stay
 * where they were instead of giving way to an empty bar. */

/* The window the dialog window belongs to, following WM_TRANSIENT_FOR up to
   maxDepth times, whose menus hasMenu reports, or 0.  ownerOf gives the
   window a window is transient for, or 0.  A loop of owners ends the walk. */
unsigned long MenuTransientOwnerWithMenu(unsigned long window, unsigned int maxDepth,
                                         unsigned long (^ownerOf)(unsigned long window),
                                         BOOL (^hasMenu)(unsigned long window));

/* The window that window is transient for, or 0 (also for the root window,
   which some toolkits name for a dialog of the whole program). */
unsigned long MenuTransientOwnerOfWindow(Display *display, unsigned long window);
