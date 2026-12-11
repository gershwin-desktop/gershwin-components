/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLBitmapIO_h
#define PLBitmapIO_h

#import <AppKit/AppKit.h>

@class PLBitmap;
@class PLEdits;

/**
 * Between picture files, image reps and the plain pixels the edits are
 * made on.  Nothing here draws, so it runs on any thread.
 */

/// The picture in the file at PATH, upright as ORIENTATION says, made
/// REDUCE times smaller while it is read (1 keeps its size); nil when
/// it cannot be read.
PLBitmap *PLBitmapFromFile(NSString *path, NSInteger orientation, NSUInteger reduce);

/// How much a picture LONGSIDE pixels long can be reduced while read and
/// still give MAXSIDE pixels of a part CROPFRACTION of it.
NSUInteger PLReduceFactor(NSUInteger longSide, NSUInteger maxSide, double cropFraction);

/// The photo at PATH with its edits, at most MAXSIDE long (0 for full).
PLBitmap *PLRenderFile(NSString *path, NSInteger orientation, PLEdits *edits, NSUInteger maxSide,
                       NSInteger width, NSInteger height);

NSBitmapImageRep *PLRepFromBitmap(PLBitmap *bitmap, BOOL alpha);
NSImage *PLImageFromBitmap(PLBitmap *bitmap);
/// As a JPEG (QUALITY 0 to 1) or a PNG file.
NSData *PLEncodeBitmap(PLBitmap *bitmap, BOOL png, double quality);

#endif /* PLBitmapIO_h */
