/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLRatingView_h
#define PLRatingView_h

#import <AppKit/AppKit.h>

/**
 * Five stars to rate a photo with: a click on a star gives that many, a
 * click on the last star lit takes the rating away.  Sends its action
 * when the rating changes.
 */
@interface PLRatingView : NSControl
/// 0 to 5; -1 shows the stars of photos rated differently, all dim.
@property (nonatomic, assign) NSInteger rating;
/// The rating as a fixed size: five stars with a gap.
+ (NSSize)preferredSize;
@end

#endif /* PLRatingView_h */
