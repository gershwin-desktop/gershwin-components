/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLGlyphs.h"
#include <math.h>

/// A point at fractions of R (from its lower left).
static NSPoint at(NSRect r, CGFloat fx, CGFloat fy)
{
    return NSMakePoint(NSMinX(r) + NSWidth(r) * fx, NSMinY(r) + NSHeight(r) * fy);
}

static NSRect part(NSRect r, CGFloat fx, CGFloat fy, CGFloat fw, CGFloat fh)
{
    return NSMakeRect(NSMinX(r) + NSWidth(r) * fx, NSMinY(r) + NSHeight(r) * fy, NSWidth(r) * fw,
                      NSHeight(r) * fh);
}

static void strokeRounded(NSRect r, CGFloat radius, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, line / 2, line / 2)
                                                      xRadius:radius yRadius:radius];
    [p setLineWidth:line];
    [p stroke];
}

/// A picture: a frame with a hill and a sun in it.
static void picture(NSRect r, CGFloat line, BOOL sun)
{
    strokeRounded(r, line, line);
    NSBezierPath *hill = [NSBezierPath bezierPath];
    [hill moveToPoint:at(r, 0.12, 0.14)];
    [hill lineToPoint:at(r, 0.42, 0.55)];
    [hill lineToPoint:at(r, 0.60, 0.34)];
    [hill lineToPoint:at(r, 0.70, 0.45)];
    [hill lineToPoint:at(r, 0.88, 0.14)];
    [hill closePath];
    [hill fill];
    if (sun) {
        CGFloat d = NSWidth(r) * 0.16;
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(r) + NSWidth(r) * 0.64,
                                                           NSMinY(r) + NSHeight(r) * 0.62, d, d)] fill];
    }
}

/// An arrow head with its tip at TIP, pointing at ANGLE (radians).
static void arrowHead(NSPoint tip, CGFloat size, CGFloat angle)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:tip];
    [p lineToPoint:NSMakePoint(tip.x - size * cos(angle - 0.6), tip.y - size * sin(angle - 0.6))];
    [p lineToPoint:NSMakePoint(tip.x - size * cos(angle + 0.6), tip.y - size * sin(angle + 0.6))];
    [p closePath];
    [p fill];
}

static void chevron(NSRect r, BOOL right, CGFloat line)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p setLineWidth:line * 1.4];
    [p setLineCapStyle:NSRoundLineCapStyle];
    [p setLineJoinStyle:NSRoundLineJoinStyle];
    CGFloat x0 = right ? 0.36 : 0.64;
    CGFloat x1 = right ? 0.66 : 0.34;
    [p moveToPoint:at(r, x0, 0.18)];
    [p lineToPoint:at(r, x1, 0.5)];
    [p lineToPoint:at(r, x0, 0.82)];
    [p stroke];
}

/// A tray (open box) with an arrow going in (down) or out (up).
static void tray(NSRect r, BOOL in, CGFloat line)
{
    NSBezierPath *box = [NSBezierPath bezierPath];
    [box setLineWidth:line];
    [box moveToPoint:at(r, 0.1, 0.45)];
    [box lineToPoint:at(r, 0.1, 0.1)];
    [box lineToPoint:at(r, 0.9, 0.1)];
    [box lineToPoint:at(r, 0.9, 0.45)];
    [box stroke];
    NSBezierPath *shaft = [NSBezierPath bezierPath];
    [shaft setLineWidth:line * 1.3];
    [shaft moveToPoint:at(r, 0.5, in ? 0.92 : 0.28)];
    [shaft lineToPoint:at(r, 0.5, in ? 0.42 : 0.72)];
    [shaft stroke];
    arrowHead(at(r, 0.5, in ? 0.26 : 0.94), NSWidth(r) * 0.3, in ? -M_PI / 2 : M_PI / 2);
}

/// A curved arrow turning a quarter, clockwise or not.
static void turnArrow(NSRect r, BOOL clockwise, CGFloat line)
{
    NSPoint c = at(r, 0.5, 0.42);
    CGFloat radius = NSWidth(r) * 0.32;
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc setLineWidth:line * 1.3];
    // Over the top, from one side round to the other
    CGFloat from = clockwise ? 200 : -20;
    CGFloat to = clockwise ? 20 : 160;
    [arc appendBezierPathWithArcWithCenter:c radius:radius startAngle:from endAngle:to clockwise:clockwise];
    [arc stroke];
    CGFloat end = to * M_PI / 180.0;
    NSPoint tip = NSMakePoint(c.x + radius * cos(end), c.y + radius * sin(end));
    // The tangent at the end, in the direction of travel
    CGFloat heading = clockwise ? end - M_PI / 2 : end + M_PI / 2;
    tip = NSMakePoint(tip.x + cos(heading) * line, tip.y + sin(heading) * line);
    arrowHead(tip, NSWidth(r) * 0.3, heading);
}

@implementation PLGlyphs

+ (NSBezierPath *)starInRect:(NSRect)rect
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    NSPoint c = NSMakePoint(NSMidX(rect), NSMidY(rect) - NSHeight(rect) * 0.04);
    CGFloat outer = MIN(NSWidth(rect), NSHeight(rect)) / 2.0;
    CGFloat inner = outer * 0.45;
    int i;
    for (i = 0; i < 10; i++) {
        CGFloat radius = (i % 2 == 0) ? outer : inner;
        CGFloat a = M_PI / 2 + i * M_PI / 5;
        NSPoint pt = NSMakePoint(c.x + radius * cos(a), c.y + radius * sin(a));
        if (i == 0) {
            [p moveToPoint:pt];
        } else {
            [p lineToPoint:pt];
        }
    }
    [p closePath];
    return p;
}

+ (void)drawGlyph:(NSString *)name inRect:(NSRect)r
{
    CGFloat w = NSWidth(r);
    CGFloat line = MAX(1.0, floor(w / 12.0));

    if ([name isEqual:@"photos"]) {
        picture(part(r, 0.02, 0.12, 0.96, 0.76), line, YES);
    } else if ([name isEqual:@"events"]) {
        // Two pictures, one behind the other
        NSRect back = part(r, 0.22, 0.30, 0.76, 0.62);
        strokeRounded(back, line, line);
        NSRect front = part(r, 0.02, 0.06, 0.76, 0.62);
        [[NSGraphicsContext currentContext] saveGraphicsState];
        [[NSColor clearColor] set];
        [[NSGraphicsContext currentContext] setCompositingOperation:NSCompositeCopy];
        NSRectFill(NSInsetRect(front, line, line));
        [[NSGraphicsContext currentContext] restoreGraphicsState];
        picture(front, line, NO);
    } else if ([name isEqual:@"lastImport"] || [name isEqual:@"import"]) {
        tray(r, YES, line);
    } else if ([name isEqual:@"export"]) {
        tray(r, NO, line);
    } else if ([name isEqual:@"recent"]) {
        NSRect face = NSInsetRect(r, w * 0.06, w * 0.06);
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(face, line / 2, line / 2)];
        [ring setLineWidth:line];
        [ring stroke];
        NSBezierPath *hands = [NSBezierPath bezierPath];
        [hands setLineWidth:line * 1.2];
        [hands setLineCapStyle:NSRoundLineCapStyle];
        [hands moveToPoint:at(r, 0.5, 0.78)];
        [hands lineToPoint:at(r, 0.5, 0.5)];
        [hands lineToPoint:at(r, 0.7, 0.38)];
        [hands stroke];
    } else if ([name isEqual:@"album"]) {
        // A bound album: cover and spine
        NSRect cover = part(r, 0.14, 0.04, 0.74, 0.92);
        strokeRounded(cover, line, line);
        NSRectFill(NSMakeRect(NSMinX(cover), NSMinY(cover), w * 0.16, NSHeight(cover)));
        picture(part(r, 0.38, 0.36, 0.42, 0.32), MAX(1, line * 0.8), NO);
    } else if ([name isEqual:@"smart"]) {
        NSRect cover = part(r, 0.14, 0.04, 0.74, 0.92);
        strokeRounded(cover, line, line);
        NSRectFill(NSMakeRect(NSMinX(cover), NSMinY(cover), w * 0.16, NSHeight(cover)));
        // Rules: lines of falling length
        NSRectFill(part(r, 0.40, 0.66, 0.40, 0.08));
        NSRectFill(part(r, 0.40, 0.46, 0.30, 0.08));
        NSRectFill(part(r, 0.40, 0.26, 0.20, 0.08));
    } else if ([name isEqual:@"folder"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line];
        [p setLineJoinStyle:NSRoundLineJoinStyle];
        [p moveToPoint:at(r, 0.06, 0.14)];
        [p lineToPoint:at(r, 0.06, 0.84)];
        [p lineToPoint:at(r, 0.38, 0.84)];
        [p lineToPoint:at(r, 0.48, 0.72)];
        [p lineToPoint:at(r, 0.94, 0.72)];
        [p lineToPoint:at(r, 0.94, 0.14)];
        [p closePath];
        [p stroke];
        NSRectFill(part(r, 0.06, 0.56, 0.88, 0.06));
    } else if ([name isEqual:@"trash"]) {
        NSBezierPath *can = [NSBezierPath bezierPath];
        [can setLineWidth:line];
        [can moveToPoint:at(r, 0.22, 0.74)];
        [can lineToPoint:at(r, 0.28, 0.06)];
        [can lineToPoint:at(r, 0.72, 0.06)];
        [can lineToPoint:at(r, 0.78, 0.74)];
        [can stroke];
        NSRectFill(part(r, 0.12, 0.76, 0.76, 0.08));
        NSRectFill(part(r, 0.40, 0.84, 0.20, 0.08));
        NSRectFill(part(r, 0.40, 0.16, 0.06, 0.48));
        NSRectFill(part(r, 0.54, 0.16, 0.06, 0.48));
    } else if ([name isEqual:@"plus"]) {
        CGFloat t = MAX(1.5, floor(w * 0.14));
        NSRectFill(NSMakeRect(floor(NSMidX(r) - t / 2), NSMinY(r) + w * 0.12, t, w * 0.76));
        NSRectFill(NSMakeRect(NSMinX(r) + w * 0.12, floor(NSMidY(r) - t / 2), w * 0.76, t));
    } else if ([name isEqual:@"info"]) {
        NSRect face = NSInsetRect(r, w * 0.04, w * 0.04);
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(face, line / 2, line / 2)];
        [ring setLineWidth:line];
        [ring stroke];
        NSRectFill(part(r, 0.44, 0.22, 0.12, 0.36));
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.42, 0.66, 0.16, 0.16)] fill];
    } else if ([name isEqual:@"rotateLeft"] || [name isEqual:@"rotateRight"]) {
        turnArrow(r, [name isEqual:@"rotateRight"], line);
    } else if ([name isEqual:@"slideshow"]) {
        strokeRounded(part(r, 0.02, 0.12, 0.96, 0.76), line, line);
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:at(r, 0.38, 0.28)];
        [p lineToPoint:at(r, 0.70, 0.5)];
        [p lineToPoint:at(r, 0.38, 0.72)];
        [p closePath];
        [p fill];
    } else if ([name isEqual:@"edit"] || [name isEqual:@"adjust"]) {
        // Two sliders with their knobs
        NSRectFill(part(r, 0.06, 0.68, 0.88, 0.07));
        NSRectFill(part(r, 0.06, 0.28, 0.88, 0.07));
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.22, 0.56, 0.24, 0.30)] fill];
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.56, 0.16, 0.24, 0.30)] fill];
    } else if ([name isEqual:@"crop"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line * 1.3];
        [p moveToPoint:at(r, 0.26, 0.98)];
        [p lineToPoint:at(r, 0.26, 0.26)];
        [p lineToPoint:at(r, 0.98, 0.26)];
        [p moveToPoint:at(r, 0.02, 0.74)];
        [p lineToPoint:at(r, 0.74, 0.74)];
        [p lineToPoint:at(r, 0.74, 0.02)];
        [p stroke];
    } else if ([name isEqual:@"straighten"]) {
        strokeRounded(part(r, 0.02, 0.12, 0.96, 0.76), line, line);
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line * 1.2];
        [p moveToPoint:at(r, 0.16, 0.34)];
        [p lineToPoint:at(r, 0.84, 0.66)];
        [p stroke];
    } else if ([name isEqual:@"previous"] || [name isEqual:@"back"]) {
        chevron(r, NO, line);
    } else if ([name isEqual:@"next"]) {
        chevron(r, YES, line);
    } else if ([name isEqual:@"photoSmall"]) {
        picture(part(r, 0.22, 0.28, 0.56, 0.44), MAX(1, line * 0.8), NO);
    } else if ([name isEqual:@"photoLarge"]) {
        picture(part(r, 0.0, 0.1, 1.0, 0.8), line, NO);
    } else if ([name isEqual:@"card"]) {
        // A memory card: its top right corner cut off, contacts along the top
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line];
        [p setLineJoinStyle:NSRoundLineJoinStyle];
        [p moveToPoint:at(r, 0.18, 0.04)];
        [p lineToPoint:at(r, 0.18, 0.96)];
        [p lineToPoint:at(r, 0.62, 0.96)];
        [p lineToPoint:at(r, 0.84, 0.74)];
        [p lineToPoint:at(r, 0.84, 0.04)];
        [p closePath];
        [p stroke];
        NSRectFill(part(r, 0.28, 0.70, 0.08, 0.16));
        NSRectFill(part(r, 0.42, 0.70, 0.08, 0.16));
        NSRectFill(part(r, 0.56, 0.70, 0.08, 0.16));
    } else if ([name isEqual:@"eject"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:at(r, 0.10, 0.40)];
        [p lineToPoint:at(r, 0.50, 0.88)];
        [p lineToPoint:at(r, 0.90, 0.40)];
        [p closePath];
        [p fill];
        NSRectFill(part(r, 0.10, 0.14, 0.80, 0.14));
    } else if ([name isEqual:@"video"]) {
        // A strip of film: a frame with holes along both edges
        NSRect strip = part(r, 0.04, 0.14, 0.92, 0.72);
        NSRectFill(strip);
        // The window and the holes are cut out, so whatever is behind
        // the glyph shows through them
        NSRectFillUsingOperation(part(r, 0.24, 0.30, 0.52, 0.40), NSCompositeClear);
        int i;
        for (i = 0; i < 4; i++) {
            NSRectFillUsingOperation(part(r, 0.10 + i * 0.22, 0.18, 0.10, 0.07), NSCompositeClear);
            NSRectFillUsingOperation(part(r, 0.10 + i * 0.22, 0.75, 0.10, 0.07), NSCompositeClear);
        }
    } else if ([name isEqual:@"keyword"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line];
        [p setLineJoinStyle:NSRoundLineJoinStyle];
        [p moveToPoint:at(r, 0.06, 0.5)];
        [p lineToPoint:at(r, 0.32, 0.82)];
        [p lineToPoint:at(r, 0.94, 0.82)];
        [p lineToPoint:at(r, 0.94, 0.18)];
        [p lineToPoint:at(r, 0.32, 0.18)];
        [p closePath];
        [p stroke];
        [[NSBezierPath bezierPathWithOvalInRect:part(r, 0.28, 0.42, 0.14, 0.16)] fill];
    }
}

+ (NSImage *)imageNamed:(NSString *)name size:(CGFloat)side color:(NSColor *)color
{
    static NSMutableDictionary *cache;
    if (cache == nil) {
        cache = [NSMutableDictionary dictionary];
    }
    NSColor *ink = color ?: [NSColor colorWithCalibratedWhite:0.22 alpha:1];
    NSString *key = [NSString stringWithFormat:@"%@-%g-%@", name, side, ink];
    NSImage *cached = cache[key];
    if (cached) {
        return cached;
    }
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
    [image lockFocus];
    [ink set];
    [self drawGlyph:name inRect:NSMakeRect(0, 0, side, side)];
    [image unlockFocus];
    cache[key] = image;
    return image;
}

@end
