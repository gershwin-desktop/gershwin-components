/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLEdits_h
#define PLEdits_h

#import <Foundation/Foundation.h>

/// The largest straightening angle, in degrees either way.
extern const double PLStraightenLimit;

/**
 * The changes made to a photo, kept as settings beside the untouched
 * original: quarter turns, straightening, a crop and three adjustments.
 * They are applied in that order whenever the photo is shown or
 * exported, so any of them can be changed or taken back later.
 * Immutable; the -editsBy... methods return changed copies.
 */
@interface PLEdits : NSObject <NSCopying>

/// Quarter turns clockwise, 0 to 3.
@property (nonatomic, readonly) NSInteger quarterTurns;
/// Degrees, positive turns clockwise, within PLStraightenLimit.
@property (nonatomic, readonly) double straighten;
/// The part kept, as fractions (0 to 1) of the turned and straightened
/// picture, the origin at the top left.  {0, 0, 1, 1} keeps all of it.
@property (nonatomic, readonly) NSRect crop;
/// -1 to 1, 0 leaves the picture as it is.
@property (nonatomic, readonly) double brightness;
@property (nonatomic, readonly) double contrast;
@property (nonatomic, readonly) double saturation;

/// No changes.
+ (instancetype)edits;
/// Edits read back from -propertyList; no changes for anything else.
+ (instancetype)editsWithPropertyList:(id)plist;

- (instancetype)editsByRotatingClockwise:(BOOL)clockwise;
- (instancetype)editsWithStraighten:(double)degrees;
- (instancetype)editsWithCrop:(NSRect)crop;
- (instancetype)editsWithBrightness:(double)brightness contrast:(double)contrast saturation:(double)saturation;

/// Nothing is changed: the original is shown as it is.
- (BOOL)isOriginal;
/// The colors are changed.
- (BOOL)hasAdjustments;
/// Only the values that differ from no change, for storing; nil when
/// the photo is original.
- (NSDictionary *)propertyList;

/// The size of the edited picture made from a picture of SIZE (already
/// turned upright by its camera orientation): turned, then cropped.
- (NSSize)outputSizeForSourceSize:(NSSize)size;

@end

#endif /* PLEdits_h */
