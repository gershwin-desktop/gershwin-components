/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLGlyphs.h"
#include <math.h>

static void triangle(NSRect r, BOOL right)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    if (right) {
        [p moveToPoint:NSMakePoint(NSMinX(r), NSMinY(r))];
        [p lineToPoint:NSMakePoint(NSMaxX(r), NSMidY(r))];
        [p lineToPoint:NSMakePoint(NSMinX(r), NSMaxY(r))];
    } else {
        [p moveToPoint:NSMakePoint(NSMaxX(r), NSMinY(r))];
        [p lineToPoint:NSMakePoint(NSMinX(r), NSMidY(r))];
        [p lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r))];
    }
    [p closePath];
    [p fill];
}

static void arrowHead(NSPoint tip, CGFloat size, BOOL pointsRight)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat d = pointsRight ? -size : size;
    [p moveToPoint:tip];
    [p lineToPoint:NSMakePoint(tip.x + d, tip.y + size * 0.75)];
    [p lineToPoint:NSMakePoint(tip.x + d, tip.y - size * 0.75)];
    [p closePath];
    [p fill];
}

static void noteAt(NSRect r)
{
    // A beamed pair of eighth notes
    CGFloat w = NSWidth(r);
    CGFloat h = NSHeight(r);
    NSRect head1 = NSMakeRect(NSMinX(r) + w * 0.05, NSMinY(r) + h * 0.05, w * 0.36, h * 0.26);
    NSRect head2 = NSMakeRect(NSMinX(r) + w * 0.55, NSMinY(r) + h * 0.15, w * 0.36, h * 0.26);
    [[NSBezierPath bezierPathWithOvalInRect:head1] fill];
    [[NSBezierPath bezierPathWithOvalInRect:head2] fill];
    CGFloat stem = MAX(1.0, w * 0.09);
    NSRectFill(NSMakeRect(NSMaxX(head1) - stem, NSMidY(head1), stem, h * 0.75));
    NSRectFill(NSMakeRect(NSMaxX(head2) - stem, NSMidY(head2), stem, h * 0.75));
    NSBezierPath *beam = [NSBezierPath bezierPath];
    [beam moveToPoint:NSMakePoint(NSMaxX(head1) - stem, NSMidY(head1) + h * 0.75)];
    [beam lineToPoint:NSMakePoint(NSMaxX(head2), NSMidY(head2) + h * 0.75)];
    [beam lineToPoint:NSMakePoint(NSMaxX(head2), NSMidY(head2) + h * 0.62)];
    [beam lineToPoint:NSMakePoint(NSMaxX(head1) - stem, NSMidY(head1) + h * 0.62)];
    [beam closePath];
    [beam fill];
}

@implementation SLGlyphs

+ (NSBezierPath *)starInRect:(NSRect)rect
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    NSPoint c = NSMakePoint(NSMidX(rect), NSMidY(rect) - NSHeight(rect) * 0.04);
    CGFloat outer = MIN(NSWidth(rect), NSHeight(rect)) / 2.0;
    CGFloat inner = outer * 0.45;
    int i;
    for (i = 0; i < 10; i++) {
        CGFloat r = (i % 2 == 0) ? outer : inner;
        CGFloat a = M_PI / 2 + i * M_PI / 5;
        NSPoint pt = NSMakePoint(c.x + r * cos(a), c.y + r * sin(a));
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
    CGFloat h = NSHeight(r);
    CGFloat x = NSMinX(r);
    CGFloat y = NSMinY(r);
    CGFloat line = MAX(1.0, floor(w / 10.0));

    if ([name isEqual:@"play"]) {
        triangle(NSMakeRect(x + w * 0.22, y + h * 0.12, w * 0.66, h * 0.76), YES);
    } else if ([name isEqual:@"pause"]) {
        NSRectFill(NSMakeRect(x + w * 0.2, y + h * 0.14, w * 0.22, h * 0.72));
        NSRectFill(NSMakeRect(x + w * 0.58, y + h * 0.14, w * 0.22, h * 0.72));
    } else if ([name isEqual:@"next"] || [name isEqual:@"previous"]) {
        BOOL right = [name isEqual:@"next"];
        NSRect a = NSMakeRect(x + w * 0.06, y + h * 0.22, w * 0.42, h * 0.56);
        NSRect b = NSMakeRect(x + w * 0.44, y + h * 0.22, w * 0.42, h * 0.56);
        triangle(a, right);
        triangle(b, right);
        CGFloat barX = right ? NSMaxX(b) - w * 0.02 : x + w * 0.02;
        NSRectFill(NSMakeRect(barX, y + h * 0.22, MAX(1.5, w * 0.08), h * 0.56));
    } else if ([name isEqual:@"missing"]) {
        // An exclamation mark in a ring: the file is not where it was
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, line, line)];
        [ring setLineWidth:line];
        [ring stroke];
        NSRectFill(NSMakeRect(x + w * 0.44, y + h * 0.40, w * 0.12, h * 0.36));
        NSRectFill(NSMakeRect(x + w * 0.44, y + h * 0.22, w * 0.12, h * 0.11));
    } else if ([name isEqual:@"shuffle"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line * 1.2];
        [p moveToPoint:NSMakePoint(x + w * 0.08, y + h * 0.25)];
        [p curveToPoint:NSMakePoint(x + w * 0.78, y + h * 0.75)
          controlPoint1:NSMakePoint(x + w * 0.45, y + h * 0.25)
          controlPoint2:NSMakePoint(x + w * 0.45, y + h * 0.75)];
        [p moveToPoint:NSMakePoint(x + w * 0.08, y + h * 0.75)];
        [p curveToPoint:NSMakePoint(x + w * 0.78, y + h * 0.25)
          controlPoint1:NSMakePoint(x + w * 0.45, y + h * 0.75)
          controlPoint2:NSMakePoint(x + w * 0.45, y + h * 0.25)];
        [p stroke];
        arrowHead(NSMakePoint(x + w * 0.96, y + h * 0.75), w * 0.2, YES);
        arrowHead(NSMakePoint(x + w * 0.96, y + h * 0.25), w * 0.2, YES);
    } else if ([name isEqual:@"repeat"] || [name isEqual:@"repeatOne"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p setLineWidth:line * 1.2];
        NSRect loop = NSMakeRect(x + w * 0.1, y + h * 0.22, w * 0.8, h * 0.56);
        [p appendBezierPathWithRoundedRect:loop xRadius:h * 0.2 yRadius:h * 0.2];
        [p stroke];
        // Gaps where the arrows sit
        [[NSGraphicsContext currentContext] saveGraphicsState];
        arrowHead(NSMakePoint(x + w * 0.62, NSMaxY(loop)), w * 0.2, YES);
        arrowHead(NSMakePoint(x + w * 0.38, NSMinY(loop)), w * 0.2, NO);
        [[NSGraphicsContext currentContext] restoreGraphicsState];
        if ([name isEqual:@"repeatOne"]) {
            NSFont *font = [NSFont boldSystemFontOfSize:h * 0.42];
            NSDictionary *attrs = @{NSFontAttributeName: font,
                                    NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.15 green:0.35 blue:0.75 alpha:1]};
            NSSize s = [@"1" sizeWithAttributes:attrs];
            [@"1" drawAtPoint:NSMakePoint(NSMidX(loop) - s.width / 2, NSMidY(loop) - s.height / 2)
               withAttributes:attrs];
        }
    } else if ([name isEqual:@"plus"]) {
        NSRectFill(NSMakeRect(x + w * 0.44, y + h * 0.15, w * 0.12, h * 0.7));
        NSRectFill(NSMakeRect(x + w * 0.15, y + h * 0.44, w * 0.7, h * 0.12));
    } else if ([name isEqual:@"artwork"]) {
        NSBezierPath *frame = [NSBezierPath bezierPathWithRect:NSInsetRect(r, w * 0.12, h * 0.16)];
        [frame setLineWidth:line];
        [frame stroke];
        NSBezierPath *hill = [NSBezierPath bezierPath];
        [hill moveToPoint:NSMakePoint(x + w * 0.12, y + h * 0.16)];
        [hill lineToPoint:NSMakePoint(x + w * 0.42, y + h * 0.55)];
        [hill lineToPoint:NSMakePoint(x + w * 0.6, y + h * 0.36)];
        [hill lineToPoint:NSMakePoint(x + w * 0.7, y + h * 0.46)];
        [hill lineToPoint:NSMakePoint(x + w * 0.88, y + h * 0.16)];
        [hill closePath];
        [hill fill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + w * 0.64, y + h * 0.6, w * 0.12, h * 0.12)] fill];
    } else if ([name isEqual:@"browser"]) {
        NSBezierPath *frame = [NSBezierPath bezierPathWithRect:NSInsetRect(r, w * 0.1, h * 0.18)];
        [frame setLineWidth:line];
        [frame stroke];
        NSRectFill(NSMakeRect(x + w * 0.36, y + h * 0.18, line, h * 0.64));
        NSRectFill(NSMakeRect(x + w * 0.62, y + h * 0.18, line, h * 0.64));
    } else if ([name isEqual:@"viewList"]) {
        int i;
        for (i = 0; i < 4; i++) {
            NSRectFill(NSMakeRect(x + w * 0.12, y + h * (0.18 + i * 0.19), w * 0.76, MAX(1.5, h * 0.1)));
        }
    } else if ([name isEqual:@"viewAlbum"]) {
        // A cover on the left, its songs beside it
        NSRectFill(NSMakeRect(x + w * 0.1, y + h * 0.42, w * 0.34, h * 0.4));
        int i;
        for (i = 0; i < 4; i++) {
            NSRectFill(NSMakeRect(x + w * 0.52, y + h * (0.18 + i * 0.19), w * 0.38, MAX(1.5, h * 0.1)));
        }
    } else if ([name isEqual:@"viewGrid"]) {
        int i, j;
        for (i = 0; i < 2; i++) {
            for (j = 0; j < 2; j++) {
                NSRectFill(NSMakeRect(x + w * (0.14 + i * 0.4), y + h * (0.14 + j * 0.4), w * 0.32, h * 0.32));
            }
        }
    } else if ([name isEqual:@"viewFlow"]) {
        NSRectFill(NSMakeRect(x + w * 0.32, y + h * 0.18, w * 0.36, h * 0.64));
        NSBezierPath *left = [NSBezierPath bezierPath];
        [left moveToPoint:NSMakePoint(x + w * 0.04, y + h * 0.28)];
        [left lineToPoint:NSMakePoint(x + w * 0.26, y + h * 0.22)];
        [left lineToPoint:NSMakePoint(x + w * 0.26, y + h * 0.78)];
        [left lineToPoint:NSMakePoint(x + w * 0.04, y + h * 0.72)];
        [left closePath];
        [left fill];
        NSBezierPath *right = [NSBezierPath bezierPath];
        [right moveToPoint:NSMakePoint(x + w * 0.96, y + h * 0.28)];
        [right lineToPoint:NSMakePoint(x + w * 0.74, y + h * 0.22)];
        [right lineToPoint:NSMakePoint(x + w * 0.74, y + h * 0.78)];
        [right lineToPoint:NSMakePoint(x + w * 0.96, y + h * 0.72)];
        [right closePath];
        [right fill];
    } else if ([name isEqual:@"volumeLow"] || [name isEqual:@"volumeHigh"] || [name isEqual:@"speaker"]) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(x + w * 0.08, y + h * 0.36)];
        [p lineToPoint:NSMakePoint(x + w * 0.26, y + h * 0.36)];
        [p lineToPoint:NSMakePoint(x + w * 0.48, y + h * 0.14)];
        [p lineToPoint:NSMakePoint(x + w * 0.48, y + h * 0.86)];
        [p lineToPoint:NSMakePoint(x + w * 0.26, y + h * 0.64)];
        [p lineToPoint:NSMakePoint(x + w * 0.08, y + h * 0.64)];
        [p closePath];
        [p fill];
        int waves = [name isEqual:@"volumeLow"] ? 1 : 2;
        int i;
        for (i = 0; i < waves; i++) {
            NSBezierPath *arc = [NSBezierPath bezierPath];
            [arc setLineWidth:line];
            [arc appendBezierPathWithArcWithCenter:NSMakePoint(x + w * 0.48, y + h * 0.5)
                                            radius:w * (0.18 + 0.17 * i)
                                        startAngle:-45 endAngle:45];
            [arc stroke];
        }
    } else if ([name isEqual:@"music"]) {
        noteAt(NSInsetRect(r, w * 0.08, h * 0.06));
    } else if ([name isEqual:@"podcast"]) {
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + w * 0.4, y + h * 0.48, w * 0.2, h * 0.2)] fill];
        NSRectFill(NSMakeRect(x + w * 0.45, y + h * 0.08, w * 0.1, h * 0.42));
        int i;
        for (i = 0; i < 2; i++) {
            NSBezierPath *arc = [NSBezierPath bezierPath];
            [arc setLineWidth:line];
            [arc appendBezierPathWithArcWithCenter:NSMakePoint(x + w * 0.5, y + h * 0.58)
                                            radius:w * (0.22 + 0.16 * i)
                                        startAngle:-35 endAngle:215];
            [arc stroke];
        }
    } else if ([name isEqual:@"radio"]) {
        NSBezierPath *body = [NSBezierPath bezierPath];
        [body appendBezierPathWithRoundedRect:NSMakeRect(x + w * 0.06, y + h * 0.14, w * 0.88, h * 0.52)
                                      xRadius:w * 0.08 yRadius:w * 0.08];
        [body fill];
        NSBezierPath *antenna = [NSBezierPath bezierPath];
        [antenna setLineWidth:line];
        [antenna moveToPoint:NSMakePoint(x + w * 0.22, y + h * 0.66)];
        [antenna lineToPoint:NSMakePoint(x + w * 0.78, y + h * 0.9)];
        [antenna stroke];
        [[NSColor colorWithCalibratedWhite:1 alpha:0.85] set];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + w * 0.16, y + h * 0.22, w * 0.34, h * 0.34)] fill];
        NSRectFill(NSMakeRect(x + w * 0.58, y + h * 0.44, w * 0.26, MAX(1, h * 0.06)));
        NSRectFill(NSMakeRect(x + w * 0.58, y + h * 0.32, w * 0.26, MAX(1, h * 0.06)));
    } else if ([name isEqual:@"comingUp"]) {
        // A list with a play mark at the song that comes next
        triangle(NSMakeRect(x + w * 0.04, y + h * 0.56, w * 0.26, h * 0.3), YES);
        int i;
        for (i = 0; i < 3; i++) {
            NSRectFill(NSMakeRect(x + w * 0.38, y + h * (0.66 - i * 0.24), w * 0.56, MAX(1.5, h * 0.1)));
        }
    } else if ([name isEqual:@"playlist"]) {
        int i;
        for (i = 0; i < 3; i++) {
            NSRectFill(NSMakeRect(x + w * 0.06, y + h * (0.62 - i * 0.2), w * 0.44, MAX(1.5, h * 0.09)));
        }
        noteAt(NSMakeRect(x + w * 0.5, y + h * 0.08, w * 0.46, h * 0.72));
    } else if ([name isEqual:@"folder"]) {
        // A plain file folder: a tab on the back, the front below
        NSBezierPath *back = [NSBezierPath bezierPath];
        [back moveToPoint:NSMakePoint(x + w * 0.06, y + h * 0.16)];
        [back lineToPoint:NSMakePoint(x + w * 0.06, y + h * 0.82)];
        [back lineToPoint:NSMakePoint(x + w * 0.38, y + h * 0.82)];
        [back lineToPoint:NSMakePoint(x + w * 0.46, y + h * 0.72)];
        [back lineToPoint:NSMakePoint(x + w * 0.94, y + h * 0.72)];
        [back lineToPoint:NSMakePoint(x + w * 0.94, y + h * 0.16)];
        [back closePath];
        [back setLineWidth:line];
        [back stroke];
        NSRectFill(NSMakeRect(x + w * 0.06, y + h * 0.16, w * 0.88, h * 0.44));
    } else if ([name isEqual:@"smart"]) {
        // A playlist that fills itself: lines and a gear
        int i;
        for (i = 0; i < 3; i++) {
            NSRectFill(NSMakeRect(x + w * 0.06, y + h * (0.62 - i * 0.2), w * 0.4, MAX(1.5, h * 0.09)));
        }
        NSPoint c = NSMakePoint(x + w * 0.72, y + h * 0.48);
        NSBezierPath *gear = [NSBezierPath bezierPath];
        for (i = 0; i < 16; i++) {
            CGFloat rr = (i % 2 == 0) ? w * 0.26 : w * 0.19;
            CGFloat a = i * M_PI / 8;
            NSPoint pt = NSMakePoint(c.x + rr * cos(a), c.y + rr * sin(a));
            if (i == 0) {
                [gear moveToPoint:pt];
            } else {
                [gear lineToPoint:pt];
            }
        }
        [gear closePath];
        [gear appendBezierPathWithOvalInRect:NSMakeRect(c.x - w * 0.08, c.y - w * 0.08, w * 0.16, w * 0.16)];
        [gear setWindingRule:NSEvenOddWindingRule];
        [gear fill];
    } else if ([name isEqual:@"fullScreen"] || [name isEqual:@"exitFullScreen"]) {
        // Four corners: pointing out to fill the screen, in to leave it
        BOOL out = [name isEqual:@"fullScreen"];
        CGFloat arm = w * 0.26;
        CGFloat edge = w * 0.14;
        CGFloat inner = w * 0.40;
        NSPoint corners[4] = {
            NSMakePoint(x + (out ? edge : inner), y + (out ? edge : inner)),
            NSMakePoint(x + w - (out ? edge : inner), y + (out ? edge : inner)),
            NSMakePoint(x + (out ? edge : inner), y + h - (out ? edge : inner)),
            NSMakePoint(x + w - (out ? edge : inner), y + h - (out ? edge : inner)),
        };
        for (int i = 0; i < 4; i++) {
            // Each corner's arms run towards the middle when pointing out,
            // and towards the edges when pointing in
            CGFloat dx = (i % 2 == 0) == out ? arm : -arm;
            CGFloat dy = (i < 2) == out ? arm : -arm;
            NSBezierPath *p = [NSBezierPath bezierPath];
            [p moveToPoint:NSMakePoint(corners[i].x + dx, corners[i].y)];
            [p lineToPoint:corners[i]];
            [p lineToPoint:NSMakePoint(corners[i].x, corners[i].y + dy)];
            [p setLineWidth:line];
            [p setLineCapStyle:NSSquareLineCapStyle];
            [p stroke];
        }
    } else if ([name isEqual:@"miniPlayer"]) {
        NSBezierPath *frame = [NSBezierPath bezierPathWithRect:NSInsetRect(r, w * 0.08, h * 0.3)];
        [frame setLineWidth:line];
        [frame stroke];
        triangle(NSMakeRect(x + w * 0.4, y + h * 0.38, w * 0.22, h * 0.24), YES);
    }
}

/* Images drawn into an NSImage keep X server resources until the image is
   freed, and the views ask for the same glyphs on every refresh. Images are
   therefore cached by what they show, never created per call. */
static NSMutableDictionary *glyphImageCache(void)
{
    static NSMutableDictionary *cache = nil;
    if (cache == nil) {
        cache = [NSMutableDictionary new];
    }
    return cache;
}

+ (NSImage *)imageNamed:(NSString *)name size:(CGFloat)side color:(NSColor *)color
{
    NSString *colorKey = @"default";
    if (color != nil) {
        /* Colors are compared by their components: callers build new NSColor
           objects with the same value on every refresh. */
        NSColor *rgb = [color colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
        NSAssert(rgb != nil, @"glyph color must convert to RGB");
        colorKey = [NSString stringWithFormat: @"%.4f,%.4f,%.4f,%.4f",
                    [rgb redComponent], [rgb greenComponent], [rgb blueComponent], [rgb alphaComponent]];
    }
    NSString *key = [NSString stringWithFormat: @"glyph|%@|%.2f|%@", name, side, colorKey];
    NSImage *cached = [glyphImageCache() objectForKey: key];
    if (cached != nil) {
        return cached;
    }

    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
    [image lockFocus];
    [(color ?: [NSColor colorWithCalibratedWhite:0.2 alpha:1]) set];
    [self drawGlyph:name inRect:NSMakeRect(0, 0, side, side)];
    [image unlockFocus];
    [glyphImageCache() setObject: image forKey: key];
    return image;
}

+ (NSImage *)transportImage:(NSString *)name diameter:(CGFloat)d pressed:(BOOL)pressed
{
    /* The view refreshes its transport buttons every few seconds. Each newly
       drawn image keeps X server resources (pixmaps, graphics contexts) alive
       until it is freed, so the images are created once per glyph, size and
       state and reused. */
    NSString *key = [NSString stringWithFormat: @"transport|%@|%.2f|%d", name, d, pressed];
    NSImage *cached = [glyphImageCache() objectForKey: key];
    if (cached != nil) {
        return cached;
    }

    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(d, d)];
    [image lockFocus];
    NSRect circle = NSMakeRect(0.5, 0.5, d - 1, d - 1);
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:circle];
    // Lit from above, darker while held down
    CGFloat top = pressed ? 0.70 : 0.99;
    CGFloat bottom = pressed ? 0.80 : 0.82;
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:top alpha:1]
                                                  endingColor:[NSColor colorWithCalibratedWhite:bottom alpha:1]];
    [g drawInBezierPath:ring angle:-90];
    [[NSColor colorWithCalibratedWhite:0.45 alpha:1] set];
    [ring setLineWidth:1.0];
    [ring stroke];
    [[NSColor colorWithCalibratedWhite:0.18 alpha:1] set];
    CGFloat inset = d * 0.3;
    [self drawGlyph:name inRect:NSInsetRect(NSMakeRect(0, 0, d, d), inset, inset)];
    [image unlockFocus];
    [glyphImageCache() setObject: image forKey: key];
    return image;
}

@end
