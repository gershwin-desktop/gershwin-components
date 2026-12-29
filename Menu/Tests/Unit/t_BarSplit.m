/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Where the bar's titles end and its status items begin: always on a whole
   device pixel, so no pixel is half in one view and half in the other
   (headless). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBBarSplit.h"

static BOOL OnWholePixel(CGFloat x, CGFloat scale)
{
    CGFloat pixels = x * scale;
    return fabs(pixels - rint(pixels)) < 1e-9;
}

int main(void)
{
    @autoreleasepool {
        START_SET("the split between titles and status items")
            CGFloat scales[] = { 1.0, 1.1, 1.25, 1.5, 2.0 };
            for (size_t i = 0; i < sizeof(scales) / sizeof(scales[0]); i++) {
                CGFloat scale = scales[i];
                CGFloat bar = rint(1920.0 / scale * scale) / scale;
                for (CGFloat trailing = 100.3; trailing < 101.2; trailing += 0.137) {
                    CGFloat split = MBBarSplitX(bar, 8.0, trailing, scale);
                    PASS(OnWholePixel(split, scale),
                         "scale %.2f, status width %.3f: the split is on a pixel (%.4f)",
                         scale, trailing, split);
                    PASS(bar - 8.0 - split >= trailing - 1e-9,
                         "scale %.2f, status width %.3f: the status items keep their room",
                         scale, trailing);
                    PASS(bar - 8.0 - split < trailing + 1.0 / scale + 1e-9,
                         "scale %.2f, status width %.3f: and give at most a pixel back",
                         scale, trailing);
                }
            }
            PASS(MBBarSplitX(100.0, 8.0, 0.0, 1.25) == 92.0, "no status items: the margin only");
            PASS(MBBarSplitX(100.0, 8.0, 500.0, 1.25) == 0.0, "too wide for the bar: nothing left");
        END_SET("the split between titles and status items")
    }
    return 0;
}
