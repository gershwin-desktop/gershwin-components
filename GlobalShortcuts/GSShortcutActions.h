/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What a shortcut does, in words, for the list.  The screenshot commands
   the system ships are named after what they do, a lone application name
   reads "Open <name>", and any other command is shown as typed: only the
   person who wrote it knows what it is for.  isApplication says whether a
   word names an installed application. */
NSString *GSActionNameForCommand(NSString *command, BOOL (^isApplication)(NSString *name));
