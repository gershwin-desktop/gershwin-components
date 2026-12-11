/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSlideViews_h
#define PLSlideViews_h

#import <AppKit/AppKit.h>
#import "PLPanZoom.h"

@class PLBitmap;

/// One photo of a slideshow frame: which picture, the part of it shown
/// and how opaque it is.  Layers after the first are added to it, so a
/// dissolve never darkens.
typedef struct {
    NSInteger picture;
    PLPanZoomRect window;
    double alpha;
} PLSlideLayer;

/// What the person does in the slideshow.
@protocol PLSlideViewDelegate <NSObject>
- (void)slideViewKeyDown:(NSEvent *)event;
- (void)slideViewMouseDown:(NSEvent *)event;
- (void)slideViewMouseMoved:(NSEvent *)event;
@end

/**
 * Draws slideshow frames: pictures are handed over once, as they are
 * made, then each frame only says which are shown where.
 */
@protocol PLSlideRendering <NSObject>
@property (nonatomic, weak) id<PLSlideViewDelegate> slideDelegate;
/// Ready to draw; the first frame can follow.
- (void)prepareToDraw;
/// The longest picture side it can show.
- (NSUInteger)maximumPictureSide;
/// The size of the screen it draws on, in pixels.
- (NSSize)pixelSize;
- (void)addPicture:(PLBitmap *)bitmap key:(NSInteger)key;
- (void)removePictureWithKey:(NSInteger)key;
- (BOOL)hasPictureWithKey:(NSInteger)key;
/// The line of help shown over the photos, or nil.
- (void)setOverlayText:(NSString *)text;
- (void)drawLayers:(const PLSlideLayer *)layers count:(NSUInteger)count overlayAlpha:(double)overlayAlpha;
/// Lets go of the pictures and the drawing surface, before the window
/// goes.
- (void)finishDrawing;
@end

/// Drawn with OpenGL: the photos are textures and every frame is cheap.
@interface PLSlideGLView : NSOpenGLView <PLSlideRendering>
/// A GL view on whole screen, or nil when there is no OpenGL.
+ (instancetype)viewWithFrame:(NSRect)frame;
@end

/// Drawn by AppKit, for systems without OpenGL.
@interface PLSlideImageView : NSView <PLSlideRendering>
@end

#endif /* PLSlideViews_h */
