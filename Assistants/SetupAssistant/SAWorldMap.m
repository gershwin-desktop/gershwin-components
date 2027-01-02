/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SAWorldMap.h"
#include <math.h>

/* The latitudes shown: Antarctica has no cities to pick, and leaving it
 * out gives the inhabited land the room. */
static const CGFloat kSANorth = 84.0;
static const CGFloat kSASouth = -57.0;

/* The land outlines in degrees, read once. */
static NSBezierPath *SALandPath(void)
{
    static NSBezierPath *land = nil;
    if (land != nil) {
        return land;
    }
    land = [NSBezierPath bezierPath];
    /* The bundle this code is in: the Date and Time pane shows the map too. */
    NSString *path = [[NSBundle bundleForClass:[SAWorldMapView class]]
        pathForResource:@"WorldLand" ofType:@"txt"];
    NSString *text = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line length] == 0 || [line hasPrefix:@"#"]) {
            continue;
        }
        BOOL first = YES;
        for (NSString *pair in [line componentsSeparatedByString:@" "]) {
            NSArray *values = [pair componentsSeparatedByString:@","];
            if ([values count] != 2) {
                continue;
            }
            /* Tenths of a degree. */
            NSPoint point = NSMakePoint([[values objectAtIndex:0] doubleValue] / 10.0,
                                        [[values objectAtIndex:1] doubleValue] / 10.0);
            if (first) {
                [land moveToPoint:point];
                first = NO;
            } else {
                [land lineToPoint:point];
            }
        }
        if (!first) {
            [land closePath];
        }
    }
    return land;
}

@implementation SAWorldMapView

+ (CGFloat)heightForWidth:(CGFloat)width
{
    return floor(width * (kSANorth - kSASouth) / 360.0);
}

- (NSRect)mapRect
{
    return NSInsetRect([self bounds], 1.0, 1.0);
}

/* Degrees to the view and back, longitude across and latitude up. */
- (NSAffineTransform *)degreesToView
{
    NSRect map = [self mapRect];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:NSMinX(map) + NSWidth(map) / 2.0 yBy:NSMinY(map)];
    [transform scaleXBy:NSWidth(map) / 360.0 yBy:NSHeight(map) / (kSANorth - kSASouth)];
    [transform translateXBy:0.0 yBy:-kSASouth];
    return transform;
}

- (NSPoint)pointForLongitude:(double)longitude latitude:(double)latitude
{
    return [[self degreesToView] transformPoint:NSMakePoint(longitude, latitude)];
}

/* The hours the picked zone is ahead of UTC now, summer time included. */
- (double)selectedOffsetHours
{
    NSTimeZone *zone = [NSTimeZone timeZoneWithName:[self.selectedZone objectForKey:@"zone"]];
    return zone ? [zone secondsFromGMT] / 3600.0 : 0.0;
}

/* The hour band of the picked zone in degrees, also where it runs over
 * the date line. */
- (NSArray *)selectedBands
{
    if (self.selectedZone == nil) {
        return @[];
    }
    double west = [self selectedOffsetHours] * 15.0 - 7.5;
    NSMutableArray *bands = [NSMutableArray array];
    for (double shift = -360.0; shift <= 360.0; shift += 360.0) {
        NSRect band = NSMakeRect(west + shift, kSASouth, 15.0, kSANorth - kSASouth);
        NSRect visible = NSIntersectionRect(band, NSMakeRect(-180.0, kSASouth, 360.0, kSANorth - kSASouth));
        if (!NSIsEmptyRect(visible)) {
            [bands addObject:[NSValue valueWithRect:visible]];
        }
    }
    return bands;
}

- (void)drawRect:(NSRect)rect
{
    NSRect map = [self mapRect];
    NSAffineTransform *transform = [self degreesToView];
    CGFloat pointsPerDegree = NSWidth(map) / 360.0;

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(map);

    /* Outside the picked zone the map is dimmed, a deep sea and gray land,
     * so the lit band stands out. The sea is a little lighter toward the
     * equator. */
    NSGradient *sea = [[NSGradient alloc] initWithColorsAndLocations:
        [NSColor colorWithCalibratedRed:0.24 green:0.38 blue:0.56 alpha:1.0], 0.0,
        [NSColor colorWithCalibratedRed:0.33 green:0.48 blue:0.66 alpha:1.0], 0.5,
        [NSColor colorWithCalibratedRed:0.24 green:0.38 blue:0.56 alpha:1.0], 1.0, nil];
    [sea drawInRect:map angle:90.0];

    NSBezierPath *land = [transform transformBezierPath:SALandPath()];
    [land setLineJoinStyle:NSRoundLineJoinStyle];

    [[NSColor colorWithCalibratedRed:0.66 green:0.68 blue:0.66 alpha:1.0] set];
    [land fill];

    /* The picked zone's hour band, the sea and the land in it lit up. */
    for (NSValue *value in [self selectedBands]) {
        NSRect band = [value rectValue];
        NSPoint corner = [transform transformPoint:band.origin];
        NSRect area = NSMakeRect(corner.x, corner.y, NSWidth(band) * pointsPerDegree, NSHeight(map) + 2.0);
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(area);
        NSGradient *litSea = [[NSGradient alloc] initWithColorsAndLocations:
            [NSColor colorWithCalibratedRed:0.55 green:0.75 blue:0.95 alpha:1.0], 0.0,
            [NSColor colorWithCalibratedRed:0.70 green:0.85 blue:1.00 alpha:1.0], 0.5,
            [NSColor colorWithCalibratedRed:0.55 green:0.75 blue:0.95 alpha:1.0], 1.0, nil];
        [litSea drawInRect:area angle:90.0];
        [[NSColor colorWithCalibratedRed:1.00 green:0.99 blue:0.90 alpha:1.0] set];
        [land fill];
        [NSGraphicsContext restoreGraphicsState];
        /* Its edges, as a thin light line on each side. */
        [[NSColor colorWithCalibratedWhite:1.0 alpha:0.9] set];
        for (CGFloat edge = NSMinX(area); edge <= NSMaxX(area) + 0.5; edge += NSWidth(area)) {
            CGFloat x = floor(edge) + 0.5;
            [NSBezierPath strokeLineFromPoint:NSMakePoint(x, NSMinY(map)) toPoint:NSMakePoint(x, NSMaxY(map))];
        }
    }

    /* The borders of the hour bands, faintly. */
    [[NSColor colorWithCalibratedWhite:1.0 alpha:0.12] set];
    for (double longitude = -172.5; longitude < 180.0; longitude += 15.0) {
        CGFloat x = floor([transform transformPoint:NSMakePoint(longitude, 0)].x) + 0.5;
        [NSBezierPath strokeLineFromPoint:NSMakePoint(x, NSMinY(map)) toPoint:NSMakePoint(x, NSMaxY(map))];
    }

    [[NSColor colorWithCalibratedRed:0.30 green:0.36 blue:0.42 alpha:1.0] set];
    [land setLineWidth:0.75];
    [land stroke];

    /* The pin on the zone's city. */
    if (self.selectedZone != nil) {
        NSPoint city = [self pointForLongitude:[[self.selectedZone objectForKey:@"longitude"] doubleValue]
                                      latitude:[[self.selectedZone objectForKey:@"latitude"] doubleValue]];
        [[NSColor colorWithCalibratedWhite:0.0 alpha:0.3] set];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(city.x - 4.5, city.y - 6.0, 10.0, 10.0)] fill];
        [[NSColor whiteColor] set];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(city.x - 5.0, city.y - 5.0, 10.0, 10.0)] fill];
        [[NSColor colorWithCalibratedRed:0.86 green:0.16 blue:0.11 alpha:1.0] set];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(city.x - 3.5, city.y - 3.5, 7.0, 7.0)] fill];
    }
    [NSGraphicsContext restoreGraphicsState];

    [[NSColor colorWithCalibratedWhite:0.55 alpha:1.0] set];
    NSFrameRect([self bounds]);
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

/* The city nearest to the click, measured on the map as it is drawn. */
- (void)mouseDown:(NSEvent *)event
{
    NSPoint click = [self convertPoint:[event locationInWindow] fromView:nil];
    NSDictionary *nearest = nil;
    CGFloat best = 0.0;
    for (NSDictionary *zone in self.zones) {
        NSPoint city = [self pointForLongitude:[[zone objectForKey:@"longitude"] doubleValue]
                                      latitude:[[zone objectForKey:@"latitude"] doubleValue]];
        CGFloat dx = fabs(city.x - click.x);
        /* Across the date line, the other way round is shorter. */
        dx = MIN(dx, NSWidth([self mapRect]) - dx);
        CGFloat distance = dx * dx + (city.y - click.y) * (city.y - click.y);
        if (nearest == nil || distance < best) {
            nearest = zone;
            best = distance;
        }
    }
    if (nearest != nil) {
        self.selectedZone = nearest;
        [self setNeedsDisplay:YES];
        if (self.picked) {
            self.picked(nearest);
        }
    }
}

@end
