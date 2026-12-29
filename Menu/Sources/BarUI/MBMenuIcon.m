/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMenuIcon.h"

/* Pixels on a side; enough for the largest scale factor a menu is drawn
   at. */
static const NSInteger MBIconSide = 36;

/* The biggest bitmap of the image: it scales down best. */
static NSBitmapImageRep *LargestBitmap(NSImage *icon)
{
    NSBitmapImageRep *source = nil;
    for (NSImageRep *rep in [icon representations]) {
        if ([rep isKindOfClass:[NSBitmapImageRep class]]
            && (source == nil || [rep pixelsWide] > [source pixelsWide])) {
            source = (NSBitmapImageRep *)rep;
        }
    }
    return source;
}

NSImage *MBMenuSizedIcon(NSImage *icon)
{
    NSBitmapImageRep *source = LargestBitmap(icon);
    if (source == nil || [source isPlanar]
        || ([source bitsPerSample] != 8 && [source bitsPerSample] != 16)) {
        return icon;
    }
    NSInteger sourceWidth = [source pixelsWide];
    NSInteger sourceHeight = [source pixelsHigh];
    NSInteger samples = [source samplesPerPixel];
    NSInteger sourceRow = [source bytesPerRow];
    const unsigned char *src = [source bitmapData];
    /* Icons come grey or colour, with or without a transparency channel,
       one or two bytes per sample. */
    BOOL wide = [source bitsPerSample] == 16;
    BOOL hasAlpha = [source hasAlpha];
    BOOL colour = (samples - (hasAlpha ? 1 : 0)) >= 3;
    if (src == NULL || sourceWidth <= 0 || sourceHeight <= 0 || samples <= 0
        || (sourceWidth <= MBIconSide && sourceHeight <= MBIconSide)) {
        return icon;
    }
    NSBitmapImageRep *small = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:MBIconSide pixelsHigh:MBIconSide
                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                  colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    unsigned char *dst = [small bitmapData];
    if (dst == NULL) {
        return icon;
    }
    NSInteger smallRow = [small bytesPerRow];
    for (NSInteger y = 0; y < MBIconSide; y++) {
        NSInteger firstRow = y * sourceHeight / MBIconSide;
        NSInteger lastRow = MAX(firstRow + 1, (y + 1) * sourceHeight / MBIconSide);
        for (NSInteger x = 0; x < MBIconSide; x++) {
            NSInteger firstColumn = x * sourceWidth / MBIconSide;
            NSInteger lastColumn = MAX(firstColumn + 1, (x + 1) * sourceWidth / MBIconSide);
            unsigned long red = 0, green = 0, blue = 0, alpha = 0, taken = 0;
            for (NSInteger sy = firstRow; sy < lastRow; sy++) {
                const unsigned char *row = src + sy * sourceRow;
                for (NSInteger sx = firstColumn; sx < lastColumn; sx++) {
                    const unsigned char *pixel = row + sx * samples * (wide ? 2 : 1);
                    unsigned value[4] = { 0, 0, 0, 0 };
                    for (NSInteger i = 0; i < samples && i < 4; i++) {
                        value[i] = wide ? (unsigned)(((const unsigned short *)pixel)[i] >> 8)
                                        : (unsigned)pixel[i];
                    }
                    red += value[0];
                    green += colour ? value[1] : value[0];
                    blue += colour ? value[2] : value[0];
                    alpha += hasAlpha ? value[MIN(samples, 4) - 1] : 255;
                    taken++;
                }
            }
            unsigned char *out = dst + y * smallRow + x * 4;
            out[0] = (unsigned char)(red / taken);
            out[1] = (unsigned char)(green / taken);
            out[2] = (unsigned char)(blue / taken);
            out[3] = (unsigned char)(alpha / taken);
        }
    }
    [small setSize:NSMakeSize(MBIconSide, MBIconSide)];
    NSImage *scaled = [[NSImage alloc] initWithSize:NSMakeSize(MBIconSide, MBIconSide)];
    [scaled addRepresentation:small];
    return scaled;
}

NSImage *MBMenuIcon(NSString *imagePath, NSString *filePath)
{
    NSString *path = [imagePath length] > 0 ? imagePath : filePath;
    if ([path length] == 0) {
        return nil;
    }
    static NSMutableDictionary *kept = nil;
    if (kept == nil) {
        kept = [NSMutableDictionary dictionary];
    }
    NSImage *icon = kept[path];
    if (icon != nil) {
        return icon;
    }
    /* The full-size icon comes back autoreleased: without a pool of its
       own every decoded icon lives until the menu is built, and the heap
       keeps that high-water mark. */
    @autoreleasepool {
        NSImage *full = [imagePath length] > 0
            ? [[NSImage alloc] initWithContentsOfFile:imagePath]
            : [[NSWorkspace sharedWorkspace] iconForFile:filePath];
        icon = MBMenuSizedIcon(full);
    }
    if (icon != nil) {
        kept[path] = icon;
    }
    return icon;
}
