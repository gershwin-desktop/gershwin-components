/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLStatusDisplay_h
#define SLStatusDisplay_h

#import <AppKit/AppKit.h>

@class SLStatusDisplay;

/// Where each part of the display goes, in its flipped coordinates.  In
/// the slim display the title and subtitle share the title rect and the
/// subtitle rect is empty.
typedef struct {
    NSRect title;
    NSRect subtitle;
    NSRect elapsed;
    NSRect bar;
    NSRect remaining;
} SLStatusDisplayLayout;

@protocol SLStatusDisplayDelegate <NSObject>
/// The user dragged or clicked the position bar.
- (void)statusDisplay:(SLStatusDisplay *)display seekTo:(double)value;
/// The time on the right was clicked: length or time left.
- (void)statusDisplayToggleRemaining:(SLStatusDisplay *)display;
@end

/**
 * The display in the middle of the top bar: the song on two lines, the
 * time played, the length or time left, and a position bar to seek with.
 */
@interface SLStatusDisplay : NSView
@property (nonatomic, weak) id<SLStatusDisplayDelegate> delegate;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *elapsedText;
@property (nonatomic, copy) NSString *remainingText;
@property (nonatomic, assign) BOOL showsPosition;
@property (nonatomic, assign) BOOL seekEnabled;
@property (nonatomic, assign) double maxValue;
@property (nonatomic, assign) double value;
/// Smaller type, for the mini player.
@property (nonatomic, assign) BOOL compact;
/// One line of text, the title and the subtitle side by side, above the
/// position: what fits the height of a toolbar.
@property (nonatomic, assign) BOOL slim;
/// The parts' places for the current size, type and position.
- (SLStatusDisplayLayout)displayLayout;
/// The radius of the knob on the position bar.
- (CGFloat)knobRadius;
@end

#endif /* SLStatusDisplay_h */
