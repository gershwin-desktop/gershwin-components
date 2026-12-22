/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* A window along the bottom of the screen with the output of what is
   running, one line under the other. */
@interface BWLogWindowController : NSWindowController

- (instancetype)initWithTitle:(NSString *)title;

- (void)appendLog:(NSString *)text;
- (void)clearLog;

@end
