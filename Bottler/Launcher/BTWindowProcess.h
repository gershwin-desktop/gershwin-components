/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** The process that the desktop knows as the owner of a window, or 0. */
pid_t BTProcessOfWindow(unsigned int xWindow);
/** Numbers (NSNumber) of all processes with a window on the screen. */
NSSet *BTProcessesWithWindows(void);
