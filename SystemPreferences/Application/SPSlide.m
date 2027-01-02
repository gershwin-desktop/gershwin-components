/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPSlide.h"
#include <math.h>

NSRect
SPFrameWithHeight(NSRect frame, CGFloat height)
{
  /* The top is derived from the start frame once and the origin from the
   * rounded height, so no rounding can move the top by a pixel. */
  CGFloat top = rint(NSMaxY(frame));
  CGFloat whole = rint(height);

  return NSMakeRect(NSMinX(frame), top - whole, NSWidth(frame), whole);
}

NSRect
SPSlideFrame(NSRect start, CGFloat height, double fraction)
{
  /* Ease in and out */
  double eased = fraction * fraction * (3.0 - 2.0 * fraction);

  return SPFrameWithHeight(start,
    NSHeight(start) + (height - NSHeight(start)) * eased);
}

CGFloat
SPClampedHeight(NSRect frame, CGFloat height, CGFloat bottom)
{
  CGFloat room = NSMaxY(frame) - bottom;

  return height > room ? floor(room) : height;
}
