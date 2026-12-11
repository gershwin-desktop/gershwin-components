/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSlideshow_h
#define PLSlideshow_h

#import <AppKit/AppKit.h>

@class PLSlideshow;
@class PLPhoto;
@class PLThumbnailCache;

@protocol PLSlideshowDelegate <NSObject>
/// The slideshow ended (Escape, a right click) at PHOTO.
- (void)slideshowDidEnd:(PLSlideshow *)slideshow atPhoto:(PLPhoto *)photo;
@end

/**
 * The photos one after the other on the whole screen, each fading into
 * the next.  The arrow keys go back and on, Space pauses, Escape ends.
 */
@interface PLSlideshow : NSObject
@property (nonatomic, weak) id<PLSlideshowDelegate> delegate;
- (instancetype)initWithPhotos:(NSArray *)photos start:(NSUInteger)start
                    thumbnails:(PLThumbnailCache *)thumbnails seconds:(NSTimeInterval)seconds;
- (void)start;
- (void)stop;
@end

#endif /* PLSlideshow_h */
