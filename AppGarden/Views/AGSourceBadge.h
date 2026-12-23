/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Where the badge that tells the source of an application sits on its icon,
   in a flipped view: over the lower right corner and a little beyond it, so
   that it hides as little of the icon as possible. */
static inline NSRect AGSourceBadgeRect(NSRect iconRect)
{
  CGFloat side = round(NSWidth(iconRect) * 0.36);
  CGFloat overhang = round(side / 6.0);
  return NSMakeRect(NSMaxX(iconRect) - side + overhang, NSMaxY(iconRect) - side + overhang, side, side);
}
