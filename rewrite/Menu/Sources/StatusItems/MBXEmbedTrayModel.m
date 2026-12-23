/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXEmbedTrayModel.h"
#include <math.h>

unsigned long MBXEmbedDockedWindow(const long *data)
{
    if (data == NULL || data[1] != MBXEmbedTrayRequestDock) {
        return 0;
    }
    return (unsigned long)data[2];
}

BOOL MBXEmbedInfoShown(const unsigned long *info, unsigned long count)
{
    if (info == NULL || count < 2) {
        return YES;
    }
    return (info[1] & 1UL) != 0;
}

NSRect MBXEmbedIconSquare(NSRect bounds, CGFloat side)
{
    CGFloat x = floor(NSMinX(bounds) + (NSWidth(bounds) - side) / 2.0);
    CGFloat y = floor(NSMinY(bounds) + (NSHeight(bounds) - side) / 2.0);
    return NSMakeRect(x, y, side, side);
}

NSRect MBXEmbedSocketRect(NSRect rect, CGFloat windowHeight, CGFloat scale)
{
    if (scale <= 0.0) {
        scale = 1.0;
    }
    CGFloat left = round(NSMinX(rect) * scale);
    CGFloat right = round(NSMaxX(rect) * scale);
    CGFloat top = round((windowHeight - NSMaxY(rect)) * scale);
    CGFloat bottom = round((windowHeight - NSMinY(rect)) * scale);
    return NSMakeRect(left, top, MAX(1.0, right - left), MAX(1.0, bottom - top));
}

static NSString *MBTrimmed(NSString *text)
{
    if (![text isKindOfClass:[NSString class]]) {
        return @"";
    }
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *MBXEmbedItemName(NSString *instance, NSString *className, NSString *title,
                           NSArray *taken)
{
    NSString *base = @"icon";
    for (NSString *candidate in @[ MBTrimmed(instance), MBTrimmed(className), MBTrimmed(title) ]) {
        if ([candidate length] > 0) {
            base = candidate;
            break;
        }
    }
    NSString *stem = [@"Tray " stringByAppendingString:base];
    NSString *name = stem;
    for (NSUInteger n = 2; [taken containsObject:name]; n++) {
        name = [NSString stringWithFormat:@"%@ %lu", stem, (unsigned long)n];
    }
    return name;
}

/* An 8-bit channel in the bits of mask. */
static uint32_t MBChannel(unsigned value, unsigned long mask)
{
    if (mask == 0) {
        return 0;
    }
    unsigned shift = 0;
    while (((mask >> shift) & 1UL) == 0) {
        shift++;
    }
    unsigned long width = mask >> shift;
    unsigned long scaled = ((unsigned long)(value & 0xff) * width + 127) / 255;
    return (uint32_t)((scaled << shift) & mask);
}

uint32_t MBXEmbedPixel(unsigned red, unsigned green, unsigned blue, unsigned long redMask,
                       unsigned long greenMask, unsigned long blueMask, unsigned long alphaMask)
{
    return MBChannel(red, redMask) | MBChannel(green, greenMask) | MBChannel(blue, blueMask)
        | (uint32_t)(alphaMask & 0xffffffffUL);
}

NSData *MBXEmbedBackgroundPixels(NSData *rgba, NSUInteger sourceWidth, NSUInteger sourceHeight,
                                 NSUInteger width, NSUInteger height, unsigned long redMask,
                                 unsigned long greenMask, unsigned long blueMask,
                                 unsigned long alphaMask)
{
    if (width == 0 || height == 0 || sourceWidth == 0 || sourceHeight == 0
        || [rgba length] < sourceWidth * sourceHeight * 4) {
        return nil;
    }
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * sizeof(uint32_t)];
    uint32_t *out = [pixels mutableBytes];
    const uint8_t *in = [rgba bytes];
    for (NSUInteger y = 0; y < height; y++) {
        const uint8_t *row = in + MIN(y, sourceHeight - 1) * sourceWidth * 4;
        for (NSUInteger x = 0; x < width; x++) {
            const uint8_t *p = row + MIN(x, sourceWidth - 1) * 4;
            out[y * width + x] = MBXEmbedPixel(p[0], p[1], p[2], redMask, greenMask, blueMask,
                                               alphaMask);
        }
    }
    return pixels;
}
