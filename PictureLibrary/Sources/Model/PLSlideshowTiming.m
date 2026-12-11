/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshowTiming.h"
#include <math.h>

const double PLSlideFitMinimumSeconds = 2;
const double PLSlideFitMaximumSeconds = 20;

/// A photo is on its own at least this long between two transitions.
static const double kAloneSeconds = 1;

double PLSlideshowLength(NSUInteger count, double seconds, double transitionSeconds)
{
    if (count == 0) {
        return 0;
    }
    return (double)count * seconds + MAX(0, transitionSeconds);
}

double PLSlideSecondsToFit(NSUInteger count, double musicSeconds, double transitionSeconds,
                           double minSeconds, double maxSeconds, double fallback)
{
    if (count == 0 || !(musicSeconds > 0) || !isfinite(musicSeconds)) {
        return fallback;
    }
    double transition = MAX(0, transitionSeconds);
    double lowest = MAX(minSeconds, transition + kAloneSeconds);
    double highest = MAX(lowest, maxSeconds);
    // The closing fade to black is part of the music too
    double seconds = (musicSeconds - transition) / (double)count;
    return MIN(highest, MAX(lowest, seconds));
}

static uint64_t nextRandom(uint64_t *state)
{
    uint64_t z = (*state += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

NSArray *PLSlideshowOrder(NSUInteger count, NSUInteger start, BOOL shuffle, uint64_t seed)
{
    if (count == 0) {
        return @[];
    }
    start = start < count ? start : 0;
    NSMutableArray *order = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        [order addObject:@((start + i) % count)];
    }
    if (shuffle && count > 2) {
        // Fisher-Yates over all but the first, which the person chose
        uint64_t state = seed;
        for (NSUInteger i = count - 1; i > 1; i--) {
            NSUInteger j = 1 + (NSUInteger)(nextRandom(&state) % (uint64_t)i);
            [order exchangeObjectAtIndex:i withObjectAtIndex:j];
        }
    }
    return order;
}
