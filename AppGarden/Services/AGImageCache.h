/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class AGApp;

/*
 * Icon and screenshot loader with a memory and a disk cache.
 *
 * It fetches the addresses the applications name and nothing else. Those of
 * the feed are at https://appimage.github.io/database/..., which GitHub Pages
 * serves without a rate limit. Those of Build's catalog are where the
 * maker of the application keeps them, mostly raw.githubusercontent.com,
 * which throttles bursts. The applications of an AGAppSource can name any
 * host, so what arrives is of any kind until their pictureInIconData:
 * accepted it. That is why only what is on the screen is asked for.
 */
/* Twice the largest size an icon is shown at (128 points on the detail
   page), so a scaled display still has pixels to spare. */
extern const NSUInteger AGImageCacheIconPixelSize;

/* Turns what is behind an address into a picture this system reads, or into
   nil when it is not to be shown. Called on a background thread. */
typedef NSData *(^AGImageReader)(NSData *data);

@interface AGImageCache : NSObject

/* Designated initializer; nil means
 * ~/Library/Caches/io.github.gershwin-desktop.AppGarden/images */
- (instancetype)initWithCacheDirectory:(NSString *)directory NS_DESIGNATED_INITIALIZER;

- (instancetype)init;

/*
 * Memory hit or nil. Synchronous and main-thread only: a card that is being
 * laid out must not block on a fetch, it asks again once the load finishes.
 */
- (NSImage *)cachedImageForURL:(NSURL *)url;

/*
 * completion arrives on the main queue. Exactly one of image and error is
 * non-nil. A URL that already failed this launch is not requested again;
 * that is what stops a scroll from turning into a request storm, and it is
 * not a fallback: the caller shows the placeholder and the user can scroll
 * back after a relaunch.
 */
- (void)imageForURL:(NSURL *)url completion:(void (^)(NSImage *image, NSError *error))completion;
/* The same, holding a bitmap no larger than maximumPixelSize on either side
   in memory (the disk copy stays as downloaded); 0 keeps the original.
   reader is nil for a picture that is shown as it is. */
- (void)imageForURL:(NSURL *)url
   maximumPixelSize:(NSUInteger)maximumPixelSize
             reader:(AGImageReader)reader
         completion:(void (^)(NSImage *image, NSError *error))completion;

/* The icon of an application that has an iconURL, no larger than
   AGImageCacheIconPixelSize, read as the application says. */
- (void)iconForApp:(AGApp *)app completion:(void (^)(NSImage *image, NSError *error))completion;

/* Drops the pending completions for a URL when its card leaves the screen. */
- (void)cancelRequestsForURL:(NSURL *)url;

@end
