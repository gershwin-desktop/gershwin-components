/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Starting programs from the menu bar and its search.  The bar never waits
 * for a program, and never asks the toolkit's workspace to start one: that
 * starts the Workspace program when none runs, and its calls wait on
 * Distributed Objects. */

/* Starts argv (the program's path first) as a process of its own, from the
   calling thread, without waiting for it.  NO when it could not start. */
BOOL MenuLaunchProcess(NSArray *argv);

/* The command that opens path (an application, a folder or a file) in a
   process of its own: opener (the toolkit's gopen) with path, or, with no
   opener, an application bundle's own executable; nil when there is none. */
NSArray *MenuOpenCommand(NSString *path, NSString *opener);

/* Opens path with MenuOpenCommand from the calling thread, without
   waiting: the toolkit's workspace calls wait on Distributed Objects, and
   made on a thread of the bar they could deadlock with the main thread. */
BOOL MenuOpenPath(NSString *path);
