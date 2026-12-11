/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLEdits.h"
#include <math.h>

const double PLStraightenLimit = 10.0;

// Values closer than this to no change count as no change, so a slider
// dragged back to the middle leaves the photo original
static const double kEpsilon = 0.0005;

static double clampValue(double v, double low, double high)
{
    if (isnan(v)) {
        return 0;
    }
    return MAX(low, MIN(high, v));
}

static NSRect clampCrop(NSRect r)
{
    // At least a hundredth of the picture stays, and nothing outside it
    double x = clampValue(NSMinX(r), 0, 0.99);
    double y = clampValue(NSMinY(r), 0, 0.99);
    double w = clampValue(NSWidth(r), 0.01, 1 - x);
    double h = clampValue(NSHeight(r), 0.01, 1 - y);
    return NSMakeRect(x, y, w, h);
}

static BOOL isFullCrop(NSRect r)
{
    return fabs(NSMinX(r)) < kEpsilon && fabs(NSMinY(r)) < kEpsilon
        && fabs(NSWidth(r) - 1) < kEpsilon && fabs(NSHeight(r) - 1) < kEpsilon;
}

@implementation PLEdits

+ (instancetype)edits
{
    PLEdits *e = [[self alloc] init];
    e->_crop = NSMakeRect(0, 0, 1, 1);
    return e;
}

- (id)copyWithZone:(NSZone *)zone
{
    // Immutable
    return self;
}

- (PLEdits *)mutableClone
{
    PLEdits *e = [[PLEdits alloc] init];
    e->_quarterTurns = _quarterTurns;
    e->_straighten = _straighten;
    e->_crop = _crop;
    e->_brightness = _brightness;
    e->_contrast = _contrast;
    e->_saturation = _saturation;
    return e;
}

+ (instancetype)editsWithPropertyList:(id)plist
{
    PLEdits *e = [self edits];
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return e;
    }
    NSDictionary *d = plist;
    e->_quarterTurns = (([d[@"turns"] integerValue] % 4) + 4) % 4;
    e->_straighten = clampValue([d[@"straighten"] doubleValue], -PLStraightenLimit, PLStraightenLimit);
    NSArray *crop = d[@"crop"];
    if ([crop isKindOfClass:[NSArray class]] && [crop count] == 4) {
        e->_crop = clampCrop(NSMakeRect([crop[0] doubleValue], [crop[1] doubleValue],
                                        [crop[2] doubleValue], [crop[3] doubleValue]));
    }
    e->_brightness = clampValue([d[@"brightness"] doubleValue], -1, 1);
    e->_contrast = clampValue([d[@"contrast"] doubleValue], -1, 1);
    e->_saturation = clampValue([d[@"saturation"] doubleValue], -1, 1);
    return e;
}

- (instancetype)editsByRotatingClockwise:(BOOL)clockwise
{
    PLEdits *e = [self mutableClone];
    e->_quarterTurns = (_quarterTurns + (clockwise ? 1 : 3)) % 4;
    // The crop turns with the picture, so it keeps the same part of it
    NSRect c = _crop;
    if (clockwise) {
        e->_crop = NSMakeRect(1 - NSMaxY(c), NSMinX(c), NSHeight(c), NSWidth(c));
    } else {
        e->_crop = NSMakeRect(NSMinY(c), 1 - NSMaxX(c), NSHeight(c), NSWidth(c));
    }
    e->_crop = clampCrop(e->_crop);
    return e;
}

- (instancetype)editsWithStraighten:(double)degrees
{
    PLEdits *e = [self mutableClone];
    e->_straighten = clampValue(degrees, -PLStraightenLimit, PLStraightenLimit);
    return e;
}

- (instancetype)editsWithCrop:(NSRect)crop
{
    PLEdits *e = [self mutableClone];
    e->_crop = clampCrop(crop);
    return e;
}

- (instancetype)editsWithBrightness:(double)brightness contrast:(double)contrast saturation:(double)saturation
{
    PLEdits *e = [self mutableClone];
    e->_brightness = clampValue(brightness, -1, 1);
    e->_contrast = clampValue(contrast, -1, 1);
    e->_saturation = clampValue(saturation, -1, 1);
    return e;
}

- (BOOL)hasAdjustments
{
    return fabs(_brightness) >= kEpsilon || fabs(_contrast) >= kEpsilon || fabs(_saturation) >= kEpsilon;
}

- (BOOL)isOriginal
{
    return _quarterTurns == 0 && fabs(_straighten) < kEpsilon && isFullCrop(_crop) && ![self hasAdjustments];
}

- (NSDictionary *)propertyList
{
    if ([self isOriginal]) {
        return nil;
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_quarterTurns != 0) {
        d[@"turns"] = @(_quarterTurns);
    }
    if (fabs(_straighten) >= kEpsilon) {
        d[@"straighten"] = @(_straighten);
    }
    if (!isFullCrop(_crop)) {
        d[@"crop"] = @[@(NSMinX(_crop)), @(NSMinY(_crop)), @(NSWidth(_crop)), @(NSHeight(_crop))];
    }
    if (fabs(_brightness) >= kEpsilon) {
        d[@"brightness"] = @(_brightness);
    }
    if (fabs(_contrast) >= kEpsilon) {
        d[@"contrast"] = @(_contrast);
    }
    if (fabs(_saturation) >= kEpsilon) {
        d[@"saturation"] = @(_saturation);
    }
    return d;
}

- (NSSize)outputSizeForSourceSize:(NSSize)size
{
    NSSize turned = (_quarterTurns % 2) ? NSMakeSize(size.height, size.width) : size;
    return NSMakeSize(MAX(1, round(turned.width * NSWidth(_crop))),
                      MAX(1, round(turned.height * NSHeight(_crop))));
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[PLEdits class]]) {
        return NO;
    }
    NSDictionary *mine = [self propertyList] ?: @{};
    NSDictionary *theirs = [other propertyList] ?: @{};
    return [mine isEqual:theirs];
}

- (NSUInteger)hash
{
    return (NSUInteger)_quarterTurns ^ (NSUInteger)(_straighten * 1000) ^ (NSUInteger)(_brightness * 1000);
}

@end
