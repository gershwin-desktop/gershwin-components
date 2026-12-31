/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/// A window of the player: the space bar starts and pauses wherever the
/// focus is, except where a text is being typed.
@interface SLPlayerWindow : NSWindow
/// Gets -playPause:; not retained, like every target.
- (void)setPlayPauseTarget:(id)target;
@end
