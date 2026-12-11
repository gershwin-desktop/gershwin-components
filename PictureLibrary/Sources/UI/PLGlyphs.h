/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLGlyphs_h
#define PLGlyphs_h

#import <AppKit/AppKit.h>

/**
 * PictureLibrary's small pictures (sources, tools, the bars), drawn in
 * code from simple shapes, so they scale and need no picture files.
 *
 * Names: events photos lastImport recent album folder smart trash plus
 * info rotateLeft rotateRight slideshow edit crop straighten adjust
 * previous next back photoSmall photoLarge import export keyword.
 */
@interface PLGlyphs : NSObject
/// The glyph SIDE points square, in COLOR (a dark gray when nil).
+ (NSImage *)imageNamed:(NSString *)name size:(CGFloat)side color:(NSColor *)color;
/// A five-pointed star in the rect.
+ (NSBezierPath *)starInRect:(NSRect)rect;
@end

#endif /* PLGlyphs_h */
