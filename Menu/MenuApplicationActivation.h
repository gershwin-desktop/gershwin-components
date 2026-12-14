/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>

/* Bringing forward a program that runs without a window (Terminal after its
 * last window closed) when it is opened again from the Applications menu or
 * the search: launching it only reaches the program, which has no window to
 * show, so the window manager keeps the previous program in front and the
 * bar its menu.  Menu asks the window manager to make the program the
 * frontmost one, as the Dock does, and shows its application menu. */

/* The process among pids (programs whose application menu Menu has) that
   runs executable and owns no window (pidsOwningWindows), or 0.  A program
   with windows is brought forward by its windows. */
pid_t MenuWindowlessProcessForExecutable(NSString *executable, NSArray *pids,
                                         NSSet *pidsOwningWindows,
                                         NSString *(^executableForPID)(pid_t pid));

/* The executable of an application bundle, its links resolved, or nil. */
NSString *MenuBundleExecutablePath(NSString *bundlePath);

/* Asks the window manager to make the program frontmost (_ACTIVATE_APPLICATION). */
void MenuRequestApplicationActivation(Display *display, pid_t pid);
