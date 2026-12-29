/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* The programs that own windows, which both Force Quit and the power
 * actions need: found from the window manager's client list, never by
 * asking the Workspace, which may be the program that hangs (Q294). */

/* One {"name": WM_CLASS class, "pid": NSNumber} per process among the
   window records (MBXWindowRecord's keys), for those that tell both. */
NSArray *MBRunningApplicationsFromRecords(NSArray *records);

/* The same for the windows of _NET_CLIENT_LIST, read on the X thread's
   connection. */
NSArray *MBRunningApplicationsOnDisplay(Display *display);
