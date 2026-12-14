/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* About This Computer: the machine's model, processor, memory and system,
 * opened from the Command menu.  More Info... opens System Profiler. */
@interface AboutComputerPanelController : NSObject <NSWindowDelegate>

+ (instancetype)sharedController;

/* Target of the Command menu item. */
- (void)showPanel:(id)sender;

@end
