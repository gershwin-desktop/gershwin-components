/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSlideshowTiming_h
#define PLSlideshowTiming_h

#import <Foundation/Foundation.h>

/**
 * When the photos of a slideshow come.  Each photo has a slot of the
 * same length; the transition into the next photo starts at the end of
 * its slot, and the show ends with a fade to black as long as one.
 */

/// The bounds a slot is kept within when it is fitted to the music.
extern const double PLSlideFitMinimumSeconds;
extern const double PLSlideFitMaximumSeconds;

/// How long a show of COUNT photos with slots SECONDS long lasts.
double PLSlideshowLength(NSUInteger count, double seconds, double transitionSeconds);

/// The slot that makes COUNT photos last MUSICSECONDS, kept within
/// MINSECONDS and MAXSECONDS, and never shorter than the transition with
/// a moment of the photo on its own.  FALLBACK when there is no music
/// to fit (no photos, no length).
double PLSlideSecondsToFit(NSUInteger count, double musicSeconds, double transitionSeconds,
                           double minSeconds, double maxSeconds, double fallback);

/// The order COUNT photos are shown in: from START on and round to the
/// ones before it, or shuffled with START first.  SEED makes the
/// shuffle; the same seed gives the same order.
NSArray *PLSlideshowOrder(NSUInteger count, NSUInteger start, BOOL shuffle, uint64_t seed);

#endif /* PLSlideshowTiming_h */
