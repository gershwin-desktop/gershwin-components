/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SPSlide.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect start = NSMakeRect(100, 300, 668, 400);
  NSRect r;
  int i;
  BOOL topKept = YES;
  BOOL sideKept = YES;

  r = SPFrameWithHeight(start, 550);
  PASS(NSMaxY(r) == NSMaxY(start) && NSHeight(r) == 550,
    "growing moves only the bottom edge");
  r = SPFrameWithHeight(start, 200);
  PASS(NSMaxY(r) == NSMaxY(start) && NSHeight(r) == 200,
    "shrinking moves only the bottom edge");

  for (i = 0; i <= 1000; i++)
    {
      r = SPSlideFrame(start, 517, i / 1000.0);
      topKept = topKept && NSMaxY(r) == NSMaxY(start)
        && NSHeight(r) == floor(NSHeight(r));
      sideKept = sideKept && NSMinX(r) == NSMinX(start)
        && NSWidth(r) == NSWidth(start);
    }
  PASS(topKept, "the top edge stays put on every step, in whole pixels");
  PASS(sideKept, "the width and left edge stay put on every step");
  PASS(NSEqualRects(SPSlideFrame(start, 517, 0), start), "starts at the start");
  PASS(NSHeight(SPSlideFrame(start, 517, 1)) == 517, "ends at the target");

  PASS(SPClampedHeight(start, 900, 50) == NSMaxY(start) - 50,
    "a tall pane stops at the bottom of the screen, not moving the window up");
  PASS(SPClampedHeight(start, 300, 50) == 300, "a fitting pane is not clamped");

  [pool release];
  return 0;
}
