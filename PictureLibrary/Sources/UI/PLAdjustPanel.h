/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLAdjustPanel_h
#define PLAdjustPanel_h

#import <AppKit/AppKit.h>

@class PLAdjustPanel;

@protocol PLAdjustPanelDelegate <NSObject>
/// A slider moved; FINISHED when it was let go (the change is kept then,
/// shown only before).
- (void)adjustPanelDidChange:(PLAdjustPanel *)panel finished:(BOOL)finished;
@end

/**
 * The Adjust panel: brightness, contrast and saturation of the photo
 * shown large, each from -1 to 1.
 */
@interface PLAdjustPanel : NSObject

@property (nonatomic, weak) id<PLAdjustPanelDelegate> delegate;
@property (nonatomic, assign) double brightness;
@property (nonatomic, assign) double contrast;
@property (nonatomic, assign) double saturation;
/// Off while there is no photo to adjust.
@property (nonatomic, assign) BOOL enabled;

- (NSPanel *)panel;
- (BOOL)isVisible;
- (void)orderFront;
- (void)close;

@end

#endif /* PLAdjustPanel_h */
