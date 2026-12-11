/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLCovers.m - what the grid and Album Flow show.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLCovers.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("thumbnail sizes")
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(1000, 1000), 256), NSMakeSize(256, 256)),
         "a large square picture shrinks to the limit");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(1200, 600), 256), NSMakeSize(256, 128)),
         "the longer side sets the scale");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(300, 900), 256), NSMakeSize(85, 256)),
         "tall pictures too");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(100, 80), 256), NSMakeSize(100, 80)),
         "a small picture is never enlarged");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(5000, 2), 256), NSMakeSize(256, 1)),
         "never thinner than a pixel");
    PASS(NSEqualSizes(SLThumbnailSize(NSZeroSize, 256), NSZeroSize), "nothing for an empty picture");
  END_SET("thumbnail sizes")

  START_SET("covers to load")
    PASS(NSEqualRanges(SLCoverRange(50, 1000, 12), NSMakeRange(38, 25)), "around the front cover");
    PASS(NSEqualRanges(SLCoverRange(3, 1000, 12), NSMakeRange(0, 16)), "clipped at the start");
    PASS(NSEqualRanges(SLCoverRange(995, 1000, 12), NSMakeRange(983, 17)), "clipped at the end");
    PASS(NSEqualRanges(SLCoverRange(0, 5, 12), NSMakeRange(0, 5)), "all of a short list");
    PASS(NSEqualRanges(SLCoverRange(NSNotFound, 5, 12), NSMakeRange(0, 5)),
         "no selection counts as the last");
    PASS(SLCoverRange(0, 0, 12).length == 0, "nothing for an empty list");
  END_SET("covers to load")

  [arp release];
  return 0;
}
