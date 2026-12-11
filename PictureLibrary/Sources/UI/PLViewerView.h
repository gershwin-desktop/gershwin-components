/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLViewerView_h
#define PLViewerView_h

#import <AppKit/AppKit.h>

@class PLViewerView;

@protocol PLViewerViewDelegate <NSObject>
- (void)viewerShowPrevious:(PLViewerView *)viewer;
- (void)viewerShowNext:(PLViewerView *)viewer;
/// Escape: back to the grid, or out of cropping.
- (void)viewerCancel:(PLViewerView *)viewer;
/// Return while cropping: the crop is taken.
- (void)viewerConfirm:(PLViewerView *)viewer;
@optional
- (void)viewerCropDidChange:(PLViewerView *)viewer;
@end

/**
 * One photo as large as the pane allows, on a dark ground.  While
 * cropping it shows the whole (turned) photo with the part kept framed:
 * drag a corner or an edge to size the frame, its inside to move it, or
 * outside it to draw a new one.
 */
@interface PLViewerView : NSView

@property (nonatomic, weak) id<PLViewerViewDelegate> delegate;
@property (nonatomic, strong) NSImage *image;
/// Shown when there is no picture (it cannot be read, or is coming).
@property (nonatomic, copy) NSString *message;
@property (nonatomic, assign) BOOL cropping;
/// The part kept, in fractions of the picture, the origin top left.
@property (nonatomic, assign) NSRect crop;
/// Width over height the crop keeps (in pixels of the picture); 0 for
/// any shape.
@property (nonatomic, assign) CGFloat cropAspect;

/// Where the picture is drawn.
- (NSRect)imageRect;

@end

#endif /* PLViewerView_h */
