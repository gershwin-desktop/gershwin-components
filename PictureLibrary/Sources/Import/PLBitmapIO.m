/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLBitmapIO.h"
#import "PLRender.h"
#import "PLEdits.h"
#include <math.h>
#include <string.h>

/// One sample of 8 or 16 bits as 8 bits.
static inline unsigned sample8(const uint8_t *p, NSInteger bps)
{
    if (bps == 16) {
        // Stored in the machine's order
        return (unsigned)(*(const uint16_t *)p >> 8);
    }
    return *p;
}

/// The rep's pixels as RGBA, each output pixel the average of a square
/// of REDUCE by REDUCE pixels.
static PLBitmap *bitmapFromRep(NSBitmapImageRep *rep, NSUInteger reduce)
{
    NSInteger w = [rep pixelsWide];
    NSInteger h = [rep pixelsHigh];
    if (w <= 0 || h <= 0) {
        return nil;
    }
    reduce = MAX((NSUInteger)1, reduce);
    NSUInteger ow = MAX((NSUInteger)1, (NSUInteger)w / reduce);
    NSUInteger oh = MAX((NSUInteger)1, (NSUInteger)h / reduce);
    PLBitmap *out = [[PLBitmap alloc] initWithWidth:ow height:oh];
    uint8_t *dst = [out pixels];

    NSInteger bps = [rep bitsPerSample];
    NSInteger spp = [rep samplesPerPixel];
    BOOL alpha = [rep hasAlpha];
    NSString *space = [rep colorSpaceName];
    BOOL gray = [space isEqual:NSCalibratedWhiteColorSpace] || [space isEqual:NSDeviceWhiteColorSpace]
        || [space isEqual:NSDeviceBlackColorSpace] || [space isEqual:NSCalibratedBlackColorSpace];
    BOOL inverted = [space isEqual:NSDeviceBlackColorSpace] || [space isEqual:NSCalibratedBlackColorSpace];
    BOOL rgb = [space isEqual:NSCalibratedRGBColorSpace] || [space isEqual:NSDeviceRGBColorSpace];
    NSBitmapFormat format = [rep bitmapFormat];
    BOOL alphaFirst = (format & NSAlphaFirstBitmapFormat) != 0;
    BOOL premultiplied = alpha && !(format & NSAlphaNonpremultipliedBitmapFormat);
    NSInteger colors = spp - (alpha ? 1 : 0);
    BOOL plain = (bps == 8 || bps == 16) && ![rep isPlanar] && ((gray && colors == 1) || (rgb && colors == 3));

    if (!plain) {
        // Anything else (planar, CMYK, odd sample sizes): slowly, through
        // the rep's own colors
        NSUInteger x, y;
        for (y = 0; y < oh; y++) {
            for (x = 0; x < ow; x++) {
                NSColor *c = [[rep colorAtX:(NSInteger)(x * reduce) y:(NSInteger)(y * reduce)]
                    colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
                uint8_t *p = dst + (y * ow + x) * 4;
                p[0] = (uint8_t)lround([c redComponent] * 255);
                p[1] = (uint8_t)lround([c greenComponent] * 255);
                p[2] = (uint8_t)lround([c blueComponent] * 255);
                p[3] = (uint8_t)lround([c alphaComponent] * 255);
            }
        }
        return out;
    }

    const uint8_t *src = [rep bitmapData];
    NSInteger rowBytes = [rep bytesPerRow];
    NSInteger pixelBytes = spp * bps / 8;
    NSInteger sampleBytes = bps / 8;
    NSInteger colorStart = alphaFirst && alpha ? sampleBytes : 0;
    NSInteger alphaAt = alphaFirst ? 0 : colors * sampleBytes;
    NSUInteger x, y, i, j;
    for (y = 0; y < oh; y++) {
        for (x = 0; x < ow; x++) {
            unsigned long sum[4] = {0, 0, 0, 0};
            unsigned n = 0;
            for (j = 0; j < reduce; j++) {
                const uint8_t *row = src + (y * reduce + j) * rowBytes;
                for (i = 0; i < reduce; i++) {
                    const uint8_t *p = row + (x * reduce + i) * pixelBytes;
                    unsigned r, g, b, a;
                    if (gray) {
                        r = sample8(p + colorStart, bps);
                        if (inverted) {
                            r = 255 - r;
                        }
                        g = r;
                        b = r;
                    } else {
                        r = sample8(p + colorStart, bps);
                        g = sample8(p + colorStart + sampleBytes, bps);
                        b = sample8(p + colorStart + 2 * sampleBytes, bps);
                    }
                    a = alpha ? sample8(p + alphaAt, bps) : 255;
                    if (premultiplied && a > 0 && a < 255) {
                        r = MIN(255u, r * 255 / a);
                        g = MIN(255u, g * 255 / a);
                        b = MIN(255u, b * 255 / a);
                    }
                    sum[0] += r;
                    sum[1] += g;
                    sum[2] += b;
                    sum[3] += a;
                    n++;
                }
            }
            uint8_t *d = dst + (y * ow + x) * 4;
            for (i = 0; i < 4; i++) {
                d[i] = (uint8_t)(sum[i] / n);
            }
        }
    }
    return out;
}

PLBitmap *PLBitmapFromFile(NSString *path, NSInteger orientation, NSUInteger reduce)
{
    @autoreleasepool {
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data == nil) {
            return nil;
        }
        NSBitmapImageRep *rep = nil;
        @try {
            rep = [NSBitmapImageRep imageRepWithData:data];
        } @catch (NSException *e) {
            rep = nil;
        }
        if (![rep isKindOfClass:[NSBitmapImageRep class]]) {
            return nil;
        }
        PLBitmap *bitmap = bitmapFromRep(rep, reduce);
        return bitmap ? PLBitmapOriented(bitmap, orientation) : nil;
    }
}

NSUInteger PLReduceFactor(NSUInteger longSide, NSUInteger maxSide, double cropFraction)
{
    if (maxSide == 0 || longSide == 0) {
        return 1;
    }
    // Twice what is needed is read, so the final scaling still has
    // pixels to average and edges stay smooth
    double needed = 2.0 * maxSide / MAX(0.05, cropFraction);
    return MAX((NSUInteger)1, (NSUInteger)floor(longSide / needed));
}

PLBitmap *PLRenderFile(NSString *path, NSInteger orientation, PLEdits *edits, NSUInteger maxSide,
                       NSInteger width, NSInteger height)
{
    double fraction = edits ? MIN(NSWidth(edits.crop), NSHeight(edits.crop)) : 1.0;
    NSUInteger reduce = PLReduceFactor((NSUInteger)MAX(width, height), maxSide, fraction);
    PLBitmap *source = PLBitmapFromFile(path, orientation, reduce);
    if (source == nil) {
        return nil;
    }
    if ((edits == nil || [edits isOriginal]) && maxSide > 0 && source.width <= maxSide && source.height <= maxSide) {
        return source;
    }
    return PLBitmapRender(source, edits, maxSide);
}

NSBitmapImageRep *PLRepFromBitmap(PLBitmap *bitmap, BOOL alpha)
{
    NSInteger w = (NSInteger)bitmap.width;
    NSInteger h = (NSInteger)bitmap.height;
    NSInteger spp = alpha ? 4 : 3;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
                                                                 bitsPerSample:8 samplesPerPixel:spp
                                                                      hasAlpha:alpha isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace
                                                                   bytesPerRow:w * spp bitsPerPixel:spp * 8];
    uint8_t *dst = [rep bitmapData];
    const uint8_t *src = [bitmap pixels];
    if (alpha) {
        memcpy(dst, src, (size_t)(w * h * 4));
    } else {
        NSInteger k;
        for (k = 0; k < w * h; k++) {
            dst[k * 3] = src[k * 4];
            dst[k * 3 + 1] = src[k * 4 + 1];
            dst[k * 3 + 2] = src[k * 4 + 2];
        }
    }
    return rep;
}

NSImage *PLImageFromBitmap(PLBitmap *bitmap)
{
    if (bitmap == nil) {
        return nil;
    }
    // Photos are opaque, and opaque pictures draw quicker
    NSBitmapImageRep *rep = PLRepFromBitmap(bitmap, NO);
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(bitmap.width, bitmap.height)];
    [image addRepresentation:rep];
    return image;
}

NSData *PLEncodeBitmap(PLBitmap *bitmap, BOOL png, double quality)
{
    NSBitmapImageRep *rep = PLRepFromBitmap(bitmap, NO);
    if (png) {
        return [rep representationUsingType:NSPNGFileType properties:@{}];
    }
    return [rep representationUsingType:NSJPEGFileType
                             properties:@{NSImageCompressionFactor: @(quality)}];
}
