/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideViews.h"
#import "PLBitmapIO.h"
#import "PLRender.h"
#import "AppearanceMetrics.h"

/// The longest picture this view is given: AppKit scales each frame on
/// the processor, so larger ones only slow it down.
static const NSUInteger kMaximumSide = 2560;

@implementation PLSlideImageView {
    NSMutableDictionary *_images;
    NSString *_overlayText;
    PLSlideLayer _layers[4];
    NSUInteger _layerCount;
    double _overlayAlpha;
}

@synthesize slideDelegate = _slideDelegate;

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _images = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (void)prepareToDraw
{
}

- (NSUInteger)maximumPictureSide
{
    return kMaximumSide;
}

- (NSSize)pixelSize
{
    return [self convertRect:[self bounds] toView:nil].size;
}

- (void)addPicture:(PLBitmap *)bitmap key:(NSInteger)key
{
    NSImage *image = bitmap ? PLImageFromBitmap(bitmap) : nil;
    if (image) {
        _images[@(key)] = image;
    }
}

- (void)removePictureWithKey:(NSInteger)key
{
    [_images removeObjectForKey:@(key)];
}

- (BOOL)hasPictureWithKey:(NSInteger)key
{
    return _images[@(key)] != nil;
}

- (void)setOverlayText:(NSString *)text
{
    _overlayText = [text copy];
}

- (void)drawLayers:(const PLSlideLayer *)layers count:(NSUInteger)count overlayAlpha:(double)overlayAlpha
{
    _layerCount = MIN(count, sizeof(_layers) / sizeof(_layers[0]));
    if (_layerCount > 0) {
        memcpy(_layers, layers, _layerCount * sizeof(PLSlideLayer));
    }
    _overlayAlpha = overlayAlpha;
    [self display];
}

- (void)drawRect:(NSRect)rect
{
    NSRect b = [self bounds];
    [[NSColor blackColor] set];
    NSRectFill(b);
    for (NSUInteger i = 0; i < _layerCount; i++) {
        PLSlideLayer layer = _layers[i];
        NSImage *image = _images[@(layer.picture)];
        PLPanZoomRect r = layer.window;
        if (image == nil || layer.alpha <= 0 || r.width <= 0 || r.height <= 0) {
            continue;
        }
        // The whole picture placed so its window fills the view, as the
        // OpenGL view does; the photo after the first is added, so the
        // two make a whole picture while they dissolve
        NSRect whole = NSMakeRect(NSMinX(b) - r.x / r.width * NSWidth(b), NSMinY(b) - r.y / r.height * NSHeight(b),
                                  NSWidth(b) / r.width, NSHeight(b) / r.height);
        NSCompositingOperation op = i == 0 ? NSCompositeSourceOver : NSCompositePlusLighter;
        [image drawInRect:whole fromRect:NSZeroRect operation:op fraction:MIN(1, layer.alpha)
           respectFlipped:YES hints:nil];
    }
    if (_overlayText && _overlayAlpha > 0) {
        NSDictionary *attrs = @{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                                NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:1
                                                                                            alpha:_overlayAlpha]};
        NSSize s = [_overlayText sizeWithAttributes:attrs];
        NSRect h = NSMakeRect(floor(NSMidX(b) - s.width / 2 - 18), NSMaxY(b) - 48 - ceil(s.height) - 18,
                              ceil(s.width) + 36, ceil(s.height) + 18);
        [[NSColor colorWithCalibratedWhite:0.12 alpha:0.78 * _overlayAlpha] set];
        [[NSBezierPath bezierPathWithRoundedRect:h xRadius:9 yRadius:9] fill];
        [_overlayText drawAtPoint:NSMakePoint(NSMinX(h) + 18, NSMinY(h) + 9) withAttributes:attrs];
    }
}

- (void)finishDrawing
{
    [_images removeAllObjects];
    _layerCount = 0;
}

- (void)keyDown:(NSEvent *)event
{
    [_slideDelegate slideViewKeyDown:event];
}

- (void)mouseDown:(NSEvent *)event
{
    [_slideDelegate slideViewMouseDown:event];
}

- (void)rightMouseDown:(NSEvent *)event
{
    [_slideDelegate slideViewMouseDown:event];
}

- (void)mouseMoved:(NSEvent *)event
{
    [_slideDelegate slideViewMouseMoved:event];
}

@end
