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
@class PLSlideshowSettings;
@class PLSoundtrackPlayer;

@protocol PLSlideshowDelegate <NSObject>
/// The slideshow ended (Escape, a click, or its last photo) at PHOTO.
- (void)slideshowDidEnd:(PLSlideshow *)slideshow atPhoto:(PLPhoto *)photo;
@end

/**
 * The photos one after the other on the whole screen, each slowly
 * panning and zooming and dissolving into the next, with music if there
 * is a SOUNDTRACK.  The arrow keys go back and on, Space pauses both,
 * Escape or a click ends.  Drawn with OpenGL, or by AppKit where there
 * is none.
 */
@interface PLSlideshow : NSObject
@property (nonatomic, weak) id<PLSlideshowDelegate> delegate;
- (instancetype)initWithPhotos:(NSArray *)photos start:(NSUInteger)start
                    thumbnails:(PLThumbnailCache *)thumbnails settings:(PLSlideshowSettings *)settings
                    soundtrack:(PLSoundtrackPlayer *)soundtrack;
- (void)start;
- (void)stop;
@end

#endif /* PLSlideshow_h */
