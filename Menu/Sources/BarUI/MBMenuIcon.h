/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The small pictures of the Applications, System Preferences and Menu
 * Items entries (Q073, Q443).  An icon is stored at up to 1024 x 1024
 * pixels, four megabytes once decoded, and a menu draws it a line of text
 * high, so each is scaled down once, to the 36 pixels of the largest scale
 * factor, and only that copy is kept, per path. */

/* The image scaled to at most 36 x 36 by averaging its pixels by hand:
   drawing into a bitmap context gives empty images in GNUstep, and
   -lockFocus would open an X window per icon.  An image that cannot be
   read that way, or that is small already, comes back untouched; nil
   stays nil. */
NSImage *MBMenuSizedIcon(NSImage *icon);

/* The menu picture for an entry: the image file at imagePath, or where
   there is none the workspace's icon for filePath (an application, a
   folder, a document).  Read at the first call for a path, in a pool of
   its own so the full-size decode is freed at once, and kept.  nil when
   there is neither. */
NSImage *MBMenuIcon(NSString *imagePath, NSString *filePath);
