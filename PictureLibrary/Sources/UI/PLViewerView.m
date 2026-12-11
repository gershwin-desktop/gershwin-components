/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLViewerView.h"
#import "AppearanceMetrics.h"
#include <math.h>

// Between the photo and the pane's edges
static const CGFloat kMargin = METRICS_SPACE_16;
// The crop frame's handles, and how near the pointer must be to grab one
static const CGFloat kHandle = 8.0;
static const CGFloat kGrab = 8.0;
// The least a crop keeps, in points on screen
static const CGFloat kMinCrop = 24.0;

/// What a drag in the crop frame moves.
typedef NS_OPTIONS(NSUInteger, PLCropGrip) {
    PLGripNone = 0,
    PLGripLeft = 1,
    PLGripRight = 2,
    PLGripTop = 4,
    PLGripBottom = 8,
    PLGripMove = 16,
    PLGripNew = 32
};

@implementation PLViewerView
{
    PLCropGrip _grip;
    NSPoint _dragStart;
    NSRect _cropAtStart;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _crop = NSMakeRect(0, 0, 1, 1);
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

- (void)setImage:(NSImage *)image
{
    _image = image;
    [self setNeedsDisplay:YES];
}

- (void)setMessage:(NSString *)message
{
    _message = [message copy];
    [self setNeedsDisplay:YES];
}

- (void)setCropping:(BOOL)cropping
{
    _cropping = cropping;
    [self setNeedsDisplay:YES];
}

- (void)setCrop:(NSRect)crop
{
    _crop = crop;
    [self setNeedsDisplay:YES];
}

- (NSRect)imageRect
{
    NSRect b = NSInsetRect([self bounds], kMargin, kMargin);
    NSSize s = [_image size];
    if (_image == nil || s.width <= 0 || s.height <= 0 || NSWidth(b) <= 0 || NSHeight(b) <= 0) {
        return NSZeroRect;
    }
    // Shown no larger than it is, unless the picture is small
    CGFloat scale = MIN(NSWidth(b) / s.width, NSHeight(b) / s.height);
    CGFloat w = floor(s.width * scale);
    CGFloat h = floor(s.height * scale);
    return NSMakeRect(floor(NSMidX(b) - w / 2), floor(NSMidY(b) - h / 2), w, h);
}

- (NSRect)cropRectInView
{
    NSRect i = [self imageRect];
    return NSMakeRect(NSMinX(i) + NSMinX(_crop) * NSWidth(i), NSMinY(i) + NSMinY(_crop) * NSHeight(i),
                      NSWidth(_crop) * NSWidth(i), NSHeight(_crop) * NSHeight(i));
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithCalibratedWhite:0.2 alpha:1] set];
    NSRectFill(dirty);
    NSRect r = [self imageRect];
    if (_image == nil || NSIsEmptyRect(r)) {
        if ([_message length] > 0) {
            NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
            [style setAlignment:NSCenterTextAlignment];
            NSRect b = [self bounds];
            [_message drawInRect:NSMakeRect(kMargin, NSMidY(b) - METRICS_ROW_HEIGHT / 2, NSWidth(b) - 2 * kMargin,
                                            METRICS_ROW_HEIGHT)
                  withAttributes:@{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                                   NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.75 alpha:1],
                                   NSParagraphStyleAttributeName: style}];
        }
        return;
    }
    [_image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES
                 hints:nil];
    if (!_cropping) {
        return;
    }
    NSRect c = [self cropRectInView];
    // Outside the crop is dimmed
    [[NSColor colorWithCalibratedWhite:0 alpha:0.55] set];
    NSRectFillUsingOperation(NSMakeRect(NSMinX(r), NSMinY(r), NSWidth(r), NSMinY(c) - NSMinY(r)),
                             NSCompositeSourceOver);
    NSRectFillUsingOperation(NSMakeRect(NSMinX(r), NSMaxY(c), NSWidth(r), NSMaxY(r) - NSMaxY(c)),
                             NSCompositeSourceOver);
    NSRectFillUsingOperation(NSMakeRect(NSMinX(r), NSMinY(c), NSMinX(c) - NSMinX(r), NSHeight(c)),
                             NSCompositeSourceOver);
    NSRectFillUsingOperation(NSMakeRect(NSMaxX(c), NSMinY(c), NSMaxX(r) - NSMaxX(c), NSHeight(c)),
                             NSCompositeSourceOver);
    // Thirds help place what matters
    [[NSColor colorWithCalibratedWhite:1 alpha:0.35] set];
    int k;
    for (k = 1; k < 3; k++) {
        NSRectFillUsingOperation(NSMakeRect(floor(NSMinX(c) + NSWidth(c) * k / 3), NSMinY(c), 1, NSHeight(c)),
                                 NSCompositeSourceOver);
        NSRectFillUsingOperation(NSMakeRect(NSMinX(c), floor(NSMinY(c) + NSHeight(c) * k / 3), NSWidth(c), 1),
                                 NSCompositeSourceOver);
    }
    [[NSColor whiteColor] set];
    NSFrameRect(c);
    NSPoint corners[4] = {{NSMinX(c), NSMinY(c)}, {NSMaxX(c), NSMinY(c)}, {NSMinX(c), NSMaxY(c)},
                          {NSMaxX(c), NSMaxY(c)}};
    for (k = 0; k < 4; k++) {
        NSRect h = NSMakeRect(floor(corners[k].x - kHandle / 2), floor(corners[k].y - kHandle / 2), kHandle, kHandle);
        [[NSColor whiteColor] set];
        NSRectFill(h);
        [[NSColor colorWithCalibratedWhite:0 alpha:0.6] set];
        NSFrameRect(h);
    }
}

#pragma mark - Cropping

- (PLCropGrip)gripAt:(NSPoint)p
{
    NSRect c = [self cropRectInView];
    PLCropGrip g = PLGripNone;
    BOOL withinX = p.x > NSMinX(c) - kGrab && p.x < NSMaxX(c) + kGrab;
    BOOL withinY = p.y > NSMinY(c) - kGrab && p.y < NSMaxY(c) + kGrab;
    if (withinY && fabs(p.x - NSMinX(c)) <= kGrab) {
        g |= PLGripLeft;
    } else if (withinY && fabs(p.x - NSMaxX(c)) <= kGrab) {
        g |= PLGripRight;
    }
    if (withinX && fabs(p.y - NSMinY(c)) <= kGrab) {
        g |= PLGripTop;
    } else if (withinX && fabs(p.y - NSMaxY(c)) <= kGrab) {
        g |= PLGripBottom;
    }
    if (g == PLGripNone) {
        g = NSPointInRect(p, c) ? PLGripMove : PLGripNew;
    }
    return g;
}

- (void)resetCursorRects
{
    if (_cropping) {
        [self addCursorRect:[self imageRect] cursor:[NSCursor crosshairCursor]];
    }
}

/// R with a positive width and height (dragging up or left makes them
/// negative).
static NSRect standardized(NSRect r)
{
    if (r.size.width < 0) {
        r.origin.x += r.size.width;
        r.size.width = -r.size.width;
    }
    if (r.size.height < 0) {
        r.origin.y += r.size.height;
        r.size.height = -r.size.height;
    }
    return r;
}

/// R (in view points) kept inside the picture, at least kMinCrop, and
/// of the chosen shape, growing from the corner held still.
- (NSRect)constrain:(NSRect)r grip:(PLCropGrip)grip
{
    NSRect i = [self imageRect];
    r = NSIntersectionRect(standardized(r), i);
    // Too small to see: grown away from the edge held still
    if (NSWidth(r) < kMinCrop) {
        CGFloat w = MIN(kMinCrop, NSWidth(i));
        r.origin.x = (grip & PLGripLeft) ? NSMaxX(r) - w : NSMinX(r);
        r.origin.x = MAX(NSMinX(i), MIN(NSMinX(r), NSMaxX(i) - w));
        r.size.width = w;
    }
    if (NSHeight(r) < kMinCrop) {
        CGFloat h = MIN(kMinCrop, NSHeight(i));
        r.origin.y = (grip & PLGripTop) ? NSMaxY(r) - h : NSMinY(r);
        r.origin.y = MAX(NSMinY(i), MIN(NSMinY(r), NSMaxY(i) - h));
        r.size.height = h;
    }
    if (_cropAspect > 0 && NSWidth(i) > 0) {
        // The image is shown at the picture's own shape: the aspect on
        // screen is the aspect in pixels
        CGFloat aspect = _cropAspect;
        CGFloat w = NSWidth(r);
        CGFloat h = NSHeight(r);
        if (grip & (PLGripTop | PLGripBottom) && !(grip & (PLGripLeft | PLGripRight))) {
            w = h * aspect;
        } else {
            h = w / aspect;
        }
        if (w > NSWidth(i)) {
            w = NSWidth(i);
            h = w / aspect;
        }
        if (h > NSHeight(i)) {
            h = NSHeight(i);
            w = h * aspect;
        }
        CGFloat x = (grip & PLGripLeft) ? NSMaxX(r) - w : NSMinX(r);
        CGFloat y = (grip & PLGripTop) ? NSMaxY(r) - h : NSMinY(r);
        r = NSMakeRect(MAX(NSMinX(i), MIN(x, NSMaxX(i) - w)), MAX(NSMinY(i), MIN(y, NSMaxY(i) - h)), w, h);
    }
    return r;
}

- (NSRect)viewRectOfCrop:(NSRect)crop
{
    NSRect i = [self imageRect];
    return NSMakeRect(NSMinX(i) + NSMinX(crop) * NSWidth(i), NSMinY(i) + NSMinY(crop) * NSHeight(i),
                      NSWidth(crop) * NSWidth(i), NSHeight(crop) * NSHeight(i));
}

- (NSRect)cropOfViewRect:(NSRect)r
{
    NSRect i = [self imageRect];
    if (NSWidth(i) <= 0 || NSHeight(i) <= 0) {
        return NSMakeRect(0, 0, 1, 1);
    }
    return NSMakeRect((NSMinX(r) - NSMinX(i)) / NSWidth(i), (NSMinY(r) - NSMinY(i)) / NSHeight(i),
                      NSWidth(r) / NSWidth(i), NSHeight(r) / NSHeight(i));
}

- (void)fitCropToAspect
{
    if (_cropAspect <= 0) {
        return;
    }
    // The largest frame of the shape around the middle of the old one
    NSRect i = [self imageRect];
    NSRect c = [self cropRectInView];
    CGFloat w = NSWidth(c);
    CGFloat h = w / _cropAspect;
    if (h > NSHeight(c)) {
        h = NSHeight(c);
        w = h * _cropAspect;
    }
    NSRect r = NSMakeRect(NSMidX(c) - w / 2, NSMidY(c) - h / 2, w, h);
    r.origin.x = MAX(NSMinX(i), MIN(NSMinX(r), NSMaxX(i) - w));
    r.origin.y = MAX(NSMinY(i), MIN(NSMinY(r), NSMaxY(i) - h));
    [self setCrop:[self cropOfViewRect:r]];
}

- (void)setCropAspect:(CGFloat)aspect
{
    _cropAspect = aspect;
    if (_cropping) {
        [self fitCropToAspect];
        if ([_delegate respondsToSelector:@selector(viewerCropDidChange:)]) {
            [_delegate viewerCropDidChange:self];
        }
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [[self window] makeFirstResponder:self];
    if (!_cropping) {
        if ([event clickCount] == 2) {
            [_delegate viewerCancel:self];
        }
        return;
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    _grip = [self gripAt:p];
    _dragStart = p;
    _cropAtStart = _crop;
}

- (void)mouseDragged:(NSEvent *)event
{
    if (!_cropping || _grip == PLGripNone) {
        return;
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSRect i = [self imageRect];
    NSRect start = [self viewRectOfCrop:_cropAtStart];
    CGFloat dx = p.x - _dragStart.x;
    CGFloat dy = p.y - _dragStart.y;
    NSRect r = start;
    if (_grip == PLGripMove) {
        r.origin.x = MAX(NSMinX(i), MIN(NSMinX(start) + dx, NSMaxX(i) - NSWidth(start)));
        r.origin.y = MAX(NSMinY(i), MIN(NSMinY(start) + dy, NSMaxY(i) - NSHeight(start)));
        [self setCrop:[self cropOfViewRect:r]];
    } else {
        PLCropGrip grip = _grip;
        if (_grip == PLGripNew) {
            r = NSMakeRect(MIN(_dragStart.x, p.x), MIN(_dragStart.y, p.y), fabs(dx), fabs(dy));
            grip = (p.x < _dragStart.x ? PLGripLeft : PLGripRight) | (p.y < _dragStart.y ? PLGripTop : PLGripBottom);
        } else {
            CGFloat minX = NSMinX(start), maxX = NSMaxX(start), minY = NSMinY(start), maxY = NSMaxY(start);
            if (_grip & PLGripLeft) {
                minX = MIN(minX + dx, maxX - kMinCrop);
            }
            if (_grip & PLGripRight) {
                maxX = MAX(maxX + dx, minX + kMinCrop);
            }
            if (_grip & PLGripTop) {
                minY = MIN(minY + dy, maxY - kMinCrop);
            }
            if (_grip & PLGripBottom) {
                maxY = MAX(maxY + dy, minY + kMinCrop);
            }
            r = NSMakeRect(minX, minY, maxX - minX, maxY - minY);
        }
        [self setCrop:[self cropOfViewRect:[self constrain:r grip:grip]]];
    }
    if ([_delegate respondsToSelector:@selector(viewerCropDidChange:)]) {
        [_delegate viewerCropDidChange:self];
    }
}

- (void)mouseUp:(NSEvent *)event
{
    _grip = PLGripNone;
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    switch (c) {
    case NSLeftArrowFunctionKey:
    case NSUpArrowFunctionKey:
        if (!_cropping) {
            [_delegate viewerShowPrevious:self];
        }
        return;
    case NSRightArrowFunctionKey:
    case NSDownArrowFunctionKey:
    case ' ':
        if (!_cropping) {
            [_delegate viewerShowNext:self];
        }
        return;
    case 27:
        [_delegate viewerCancel:self];
        return;
    case NSCarriageReturnCharacter:
    case NSEnterCharacter:
        if (_cropping) {
            [_delegate viewerConfirm:self];
        } else {
            [_delegate viewerCancel:self];
        }
        return;
    default:
        [super keyDown:event];
    }
}

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [[self window] invalidateCursorRectsForView:self];
}

@end
