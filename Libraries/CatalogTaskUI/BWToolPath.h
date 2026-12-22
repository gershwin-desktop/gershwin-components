/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The path of a command line tool, or nil when it is not installed. An
   application started from the desktop may have a PATH without the folders
   its tools are in, so the usual ones are searched as well. */
NSString *BWToolPath(NSString *name);
