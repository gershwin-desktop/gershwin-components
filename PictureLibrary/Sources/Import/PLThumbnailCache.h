/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLThumbnailCache_h
#define PLThumbnailCache_h

#import <AppKit/AppKit.h>

@class PLPhoto;
@class PLEdits;
@class PLLibraryFolder;
@class PLBitmap;

/// Posted on the main thread when a thumbnail asked for is ready;
/// userInfo "photoID" (NSNumber).
extern NSString *const PLThumbnailDidLoadNotification;

/// The longer side of a thumbnail on disk, in pixels.
extern const NSUInteger PLThumbnailSide;

/**
 * Thumbnails of the photos as edited, kept on disk in the library
 * folder and the last few hundred in memory.  They are read or made on
 * threads of their own, the latest asked for first, so the grid can
 * ask for what it shows while it scrolls and gets those first.
 *
 * Large pictures (the photo shown large, the slideshow) are made the
 * same way, one at a time per channel: a newer request on a channel
 * makes older ones on it unneeded.
 */
@interface PLThumbnailCache : NSObject

- (instancetype)initWithFolder:(PLLibraryFolder *)folder;

/// The thumbnail if it is in memory; else nil, and it is read or made.
- (NSImage *)thumbnailForPhoto:(PLPhoto *)photo;
/// Only if it is in memory.
- (NSImage *)cachedThumbnailForPhoto:(PLPhoto *)photo;
/// Makes the thumbnails of PHOTOS that are not on disk yet, after what
/// the window asks for.
- (void)prepareThumbnailsForPhotos:(NSArray *)photos;
/// The photo was edited or deleted: its old thumbnails go.
- (void)forgetPhoto:(PLPhoto *)photo;

/// PHOTO with EDITS (its own when nil) at most SIDE pixels long, made
/// in the background; COMPLETION runs on the main thread, unless a newer
/// request on CHANNEL came first.
- (void)renderPhoto:(PLPhoto *)photo edits:(PLEdits *)edits maxSide:(NSUInteger)side
            channel:(NSString *)channel completion:(void (^)(NSImage *image))completion;
/// The same as plain pixels, for pictures that are not drawn by AppKit
/// (the slideshow's textures).
- (void)renderBitmapOfPhoto:(PLPhoto *)photo edits:(PLEdits *)edits maxSide:(NSUInteger)side
                    channel:(NSString *)channel completion:(void (^)(PLBitmap *bitmap))completion;

/// Waits for nothing and drops what is not started (when quitting).
- (void)cancelAll;

@end

#endif /* PLThumbnailCache_h */
