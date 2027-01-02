/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPExtent.h"
#include <math.h>

/* A status line waiting for its text. */
static BOOL
SPDrawsNothing(NSView *view)
{
  NSTextField *label = (NSTextField *)view;

  return [view isKindOfClass: [NSTextField class]] && ![label isEditable]
    && ![label isBezeled] && ![label drawsBackground]
    && [[label stringValue] length] == 0;
}

/* Widens the used rectangle by what is in view, in pane coordinates. */
static void
SPCollect(NSView *pane, NSView *view, NSRect *used)
{
  NSView *child;

  for (child in [view subviews])
    {
      NSRect frame;

      if (SPDrawsNothing(child))
        {
          continue;
        }
      /* A plain view only groups; it is often as large as the pane. */
      if ([child isMemberOfClass: [NSView class]] && [[child subviews] count])
        {
          SPCollect(pane, child, used);
          continue;
        }
      frame = [pane convertRect: [child frame] fromView: view];
      frame = NSIntersectionRect(frame, [pane bounds]);
      if (!NSIsEmptyRect(frame))
        {
          *used = NSIsEmptyRect(*used) ? frame : NSUnionRect(*used, frame);
        }
    }
}

NSRect
SPUsedRect(NSView *pane)
{
  NSRect used = NSZeroRect;

  SPCollect(pane, pane, &used);
  if (NSIsEmptyRect(used))
    {
      return [pane bounds];
    }
  if ([pane isFlipped])
    {
      used.origin.y = NSHeight([pane bounds]) - NSMaxY(used);
    }
  return NSIntegralRect(used);
}
