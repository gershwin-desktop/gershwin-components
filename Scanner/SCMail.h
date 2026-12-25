/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* What the Mail service "Send File" takes: the files to attach */
NSPasteboard *SCMailPasteboard(NSArray *paths);

/* Opens a new message in Mail with the files attached. NO if Mail could not
 * be asked. */
BOOL SCMailFiles(NSArray *paths);
