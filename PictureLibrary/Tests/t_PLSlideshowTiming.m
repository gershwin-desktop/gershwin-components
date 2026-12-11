/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLSlideshowTiming.m - how long a slideshow lasts, the photos spread
 * over the music within their bounds, and the order the photos come in.
 * Headless. */

#import <Foundation/Foundation.h>
#include <math.h>
#import "Testing.h"
#import "PLSlideshowTiming.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("length")
    PASS(PLSlideshowLength(0, 5, 1) == 0, "no photos, no show");
    PASS(PLSlideshowLength(10, 5, 1) == 51, "ten slots and the closing fade");
  END_SET("length")

  START_SET("fit to music")
    double s = PLSlideSecondsToFit(40, 241, 1, PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds, 3);
    PASS(fabs(s - 6) < 1e-9, "40 photos over four minutes get six seconds each");
    PASS(fabs(PLSlideshowLength(40, s, 1) - 241) < 1e-9, "and the show lasts as long as the music");
    double many = PLSlideSecondsToFit(1000, 200, 1, PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds, 3);
    PASS(many == PLSlideFitMinimumSeconds, "many photos are not rushed below the least");
    double few = PLSlideSecondsToFit(3, 600, 1, PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds, 3);
    PASS(few == PLSlideFitMaximumSeconds, "few photos do not linger past the most");
    double longFade = PLSlideSecondsToFit(1000, 200, 2.5, PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds, 3);
    PASS(fabs(longFade - 3.5) < 1e-9, "a photo is on its own a moment between long transitions");
    PASS(PLSlideSecondsToFit(10, 0, 1, 2, 20, 4) == 4, "music of no length leaves the usual time");
    PASS(PLSlideSecondsToFit(0, 100, 1, 2, 20, 4) == 4, "as do no photos");
    PASS(PLSlideSecondsToFit(10, NAN, 1, 2, 20, 4) == 4, "and a length that is not a number");
    BOOL bounded = YES;
    for (NSUInteger n = 1; n < 300; n += 7)
      {
        for (double music = 10; music < 3000; music *= 1.7)
          {
            double t = PLSlideSecondsToFit(n, music, 1, 2, 20, 3);
            bounded = bounded && t >= 2 && t <= 20;
            if (t > 2 && t < 20)
              {
                bounded = bounded && fabs(PLSlideshowLength(n, t, 1) - music) < 1e-6;
              }
          }
      }
    PASS(bounded, "within the bounds the show always fits the music exactly");
  END_SET("fit to music")

  START_SET("order")
    NSArray *plain = PLSlideshowOrder(5, 2, NO, 0);
    PASS_EQUAL(plain, (@[@2, @3, @4, @0, @1]), "from the chosen photo on and round");
    PASS_EQUAL(PLSlideshowOrder(0, 0, YES, 1), @[], "no photos, no order");
    PASS_EQUAL(PLSlideshowOrder(3, 7, NO, 0), (@[@0, @1, @2]), "a start past the end starts at the first");
    NSArray *a = PLSlideshowOrder(50, 10, YES, 1234);
    NSArray *b = PLSlideshowOrder(50, 10, YES, 1234);
    NSArray *c = PLSlideshowOrder(50, 10, YES, 99);
    PASS_EQUAL(a, b, "the same seed shuffles the same way");
    PASS(![a isEqual:c], "another seed otherwise");
    PASS([a[0] isEqual:@10], "the chosen photo comes first");
    NSSet *all = [NSSet setWithArray:a];
    PASS([a count] == 50 && [all count] == 50, "every photo comes exactly once");
    PASS(![a isEqual:PLSlideshowOrder(50, 10, NO, 0)], "and the order is mixed");
  END_SET("order")

  [arp release];
  return 0;
}
