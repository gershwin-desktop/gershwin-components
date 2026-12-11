/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

// Small copies of book covers, as the shelf shows them.  Made once from
// the full cover and kept on disk, so a launch reads a few kilobytes per
// book instead of decoding and scaling every cover.  Nothing here draws,
// so all of it may run off the main thread.
@interface BookCoverThumbnails : NSObject

// The cover scaled down to fit within max pixels, averaging the pixels each
// one covers, into 8 bit samples; a cover already that small is copied as
// it is.  nil for layouts it does not read (planar data, samples other
// than 8 or 16 bits, alpha stored first), which the caller then scales
// itself.
+ (NSBitmapImageRep *)thumbnailOfRep:(NSBitmapImageRep *)rep fittingPixels:(NSSize)max;

// Where the small copy of the cover at path is kept in dir: named after the
// whole path, as covers of different books may share a file name
+ (NSString *)thumbnailPathForCoverPath:(NSString *)path inDirectory:(NSString *)dir;

// The small copy from dir if it is newer than the cover, else made from
// the cover and written there.  nil when the cover cannot be read.
+ (NSBitmapImageRep *)thumbnailForCoverAtPath:(NSString *)path
                               cacheDirectory:(NSString *)dir
                                fittingPixels:(NSSize)max;

// Application Support/Books/Shelf Covers, made when missing
+ (NSString *)defaultCacheDirectory;

@end
