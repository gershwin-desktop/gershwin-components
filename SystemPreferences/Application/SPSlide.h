/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The window frame with this height, keeping the top edge where it is. */
NSRect SPFrameWithHeight(NSRect frame, CGFloat height);

/* The frame at this fraction of the way (0..1) from `start' to `height'. */
NSRect SPSlideFrame(NSRect start, CGFloat height, double fraction);

/* A height that does not reach below `bottom' while the top stays put. */
CGFloat SPClampedHeight(NSRect frame, CGFloat height, CGFloat bottom);
