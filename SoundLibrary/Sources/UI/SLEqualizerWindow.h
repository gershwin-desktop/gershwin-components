/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLEqualizerWindow_h
#define SLEqualizerWindow_h

#import <AppKit/AppKit.h>

@class SLPlaybackController;

/**
 * The equalizer: on and off, a preset to start from, a preamp and ten
 * band sliders.  Moving a slider is heard at once.
 */
@interface SLEqualizerWindow : NSObject

- (instancetype)initWithPlayback:(SLPlaybackController *)playback;
- (void)show;

@end

#endif /* SLEqualizerWindow_h */
