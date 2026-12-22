/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Space by kind: one bar for the whole disk the scanned folder is on,
 * split into the kinds' colors, then the rest of the disk's used space
 * (what lies outside the folder, or could not be read, and the system's
 * reserve), then the free space.  Below it each part that takes space
 * with its color and size, always in the same order.  The legend of the
 * treemap, too.
 */

#import <AppKit/AppKit.h>
#include "STKind.h"

@interface STKindsView : NSView

/// Bytes per kind, ST_KIND_COUNT of them, and the size of the disk
/// they are on and what a user may still write there (0 and 0 when not
/// known: the kinds then fill the bar alone).
- (void)setTotals:(const uint64_t *)totals capacity:(uint64_t)capacity available:(uint64_t)available;

/// The height the view needs for its width.
- (CGFloat)neededHeight;

@end
