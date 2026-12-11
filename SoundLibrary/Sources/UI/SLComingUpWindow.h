/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLComingUpWindow_h
#define SLComingUpWindow_h

#import <AppKit/AppKit.h>

@class SLPlaybackController;

/**
 * Coming Up: the songs that play after the one playing, in order, with
 * those queued by Play Next and Add to Coming Up first.  A double click
 * plays one at once.
 */
@interface SLComingUpWindow : NSObject

- (instancetype)initWithPlayback:(SLPlaybackController *)playback;
- (void)show;
/// What plays changed; refreshes if shown.
- (void)playbackDidChange;

@end

#endif /* SLComingUpWindow_h */
