/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSInteger, TorrentGlyph)
{
  TorrentGlyphFile
};

/* Transmission's own pictures come from Icons/ (license there). It takes those
 * of files and folders from the system: the folder is the file manager's, the
 * page is drawn here. */
@interface TorrentIcons : NSObject

+ (NSImage *)imageForGlyph: (TorrentGlyph)glyph size: (CGFloat)size;

/* The folder the file manager shows. */
+ (NSImage *)folderImageWithSize: (CGFloat)size;

/* One of the pictures of Icons/, by its file name. */
+ (NSImage *)imageNamed: (NSString *)name size: (CGFloat)size;

@end
