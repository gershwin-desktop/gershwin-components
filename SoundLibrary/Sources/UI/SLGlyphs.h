/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLGlyphs_h
#define SLGlyphs_h

#import <AppKit/AppKit.h>

/**
 * SoundLibrary's small pictures (transport, modes, sources), drawn in
 * code from simple shapes, so they scale and need no picture files.
 *
 * Names: play pause previous next shuffle repeat repeatOne plus artwork
 * browser viewList viewGrid viewFlow volumeLow volumeHigh speaker music
 * podcast radio playlist smart miniPlayer.
 */
@interface SLGlyphs : NSObject
+ (NSImage *)imageNamed:(NSString *)name size:(CGFloat)side color:(NSColor *)color;
/// A round transport button face with the glyph on it.
+ (NSImage *)transportImage:(NSString *)name diameter:(CGFloat)diameter pressed:(BOOL)pressed;
/// A five-pointed star in the rect.
+ (NSBezierPath *)starInRect:(NSRect)rect;
@end

#endif /* SLGlyphs_h */
