/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Space by kind: one bar split into the kinds' colors, and below it each
 * kind that takes space with its color and size, always in the same
 * order.  The legend of the treemap, too.
 */

#import <AppKit/AppKit.h>
#include "STKind.h"

@interface STKindsView : NSView

/// Bytes per kind, ST_KIND_COUNT of them.
- (void)setTotals:(const uint64_t *)totals;

/// The height the view needs for its width.
- (CGFloat)neededHeight;

@end
