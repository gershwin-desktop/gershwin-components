/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/** Gives a window rounded corners the way the window manager wants it: a
    vector outline in the _WM_SHAPE_PATH property, from which it cuts the
    window with an antialiased edge and casts a shadow that follows the
    corners.  Nothing is drawn by the window itself. */
@interface GWNotificationShape : NSObject

/** The outline of a rectangle with rounded corners as the property's
    values, for a corner radius in device pixels. */
+ (NSData *)roundedRectPathWithRadius:(CGFloat)radius;

/** Sets the outline on the window, whose corner radius is given in points.
    Does nothing when the window manager does not list _WM_SHAPE_PATH in
    _NET_SUPPORTED: the window is then a plain rectangle. */
+ (void)roundCornersOfWindow:(NSWindow *)window radius:(CGFloat)radius;

@end
