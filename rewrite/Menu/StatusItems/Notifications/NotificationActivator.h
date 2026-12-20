/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** Brings the window of the program that sent a notification to the front. */
@interface GWNotificationActivator : NSObject

/** Asks the window manager to activate the topmost window that belongs to
    the process pid, or failing that one whose WM_CLASS is one of names (a
    program may send from another process than the one that owns its
    window).  NO when no such window is there. */
+ (BOOL)activateProgramWithPid:(int)pid names:(NSArray<NSString *> *)names;

@end
