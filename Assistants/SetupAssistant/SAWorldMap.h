/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A map of the world to pick a time zone on: the land drawn from the
 * outlines in WorldLand.txt, the hour band of the chosen zone lit up, and
 * a pin on the city the zone is named after. A click picks the city
 * nearest to it. */

#import <AppKit/AppKit.h>

@interface SAWorldMapView : NSView

/* The zones to pick from, as SAZoneTableEntries reads them. */
@property (copy, nonatomic) NSArray *zones;
/* The picked zone's entry, or nil. */
@property (strong, nonatomic) NSDictionary *selectedZone;
/* Called after a click picks a zone. */
@property (copy, nonatomic) void (^picked)(NSDictionary *zone);

/* The height the map wants at a width, for its latitudes. */
+ (CGFloat)heightForWidth:(CGFloat)width;

@end
