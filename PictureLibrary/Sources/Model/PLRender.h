/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLRender_h
#define PLRender_h

#import <Foundation/Foundation.h>

@class PLEdits;

/**
 * A picture as 8-bit RGBA pixels, rows from the top, not premultiplied.
 * The edits are applied to these in plain code rather than by drawing,
 * so thumbnails, the large view and exports can be made on any thread
 * and the same way everywhere.
 */
@interface PLBitmap : NSObject
@property (nonatomic, readonly) NSUInteger width;
@property (nonatomic, readonly) NSUInteger height;
/// width * 4 bytes per row.
@property (nonatomic, readonly) NSMutableData *data;
- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height;
- (uint8_t *)pixels;
/// The pixel at X, Y as 0xRRGGBBAA, for tests.
- (uint32_t)pixelAtX:(NSUInteger)x y:(NSUInteger)y;
- (void)setPixel:(uint32_t)rgba atX:(NSUInteger)x y:(NSUInteger)y;
@end

/// The picture turned upright as its camera says (EXIF orientation 1 to
/// 8, mirrored ones included); the same bitmap when it already is.
PLBitmap *PLBitmapOriented(PLBitmap *bitmap, NSInteger orientation);

/// The edited picture, at most MAXSIDE pixels on its longer side (0 for
/// its full size): turned, straightened, cropped and adjusted.  BITMAP
/// is upright already.
PLBitmap *PLBitmapRender(PLBitmap *bitmap, PLEdits *edits, NSUInteger maxSide);

/// Brightness, contrast and saturation applied in place.
void PLBitmapAdjust(PLBitmap *bitmap, double brightness, double contrast, double saturation);

/// The size a picture of SIZE gets when it is fitted into MAXSIDE on
/// its longer side, never larger than it is (0 keeps it).
NSSize PLFitSize(NSSize size, NSUInteger maxSide);

/// How much a straightened picture is enlarged so its corners stay
/// filled: turned by DEGREES, a WIDTH by HEIGHT picture still covers
/// its own frame.
double PLStraightenZoom(double width, double height, double degrees);

#endif /* PLRender_h */
