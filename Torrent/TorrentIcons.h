/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSInteger, TorrentGlyph)
{
  TorrentGlyphOpen,
  TorrentGlyphOpenURL,
  TorrentGlyphStart,
  TorrentGlyphPause,
  TorrentGlyphRemove,
  TorrentGlyphProperties,
  TorrentGlyphOptions,
  TorrentGlyphTurtle,
  TorrentGlyphNetwork,
  TorrentGlyphFile,
  TorrentGlyphFolder,
  TorrentGlyphWarning
};

/* The pictures of the toolbar, status bar and list, drawn at any size so that
 * no raster files are shipped. */
@interface TorrentIcons : NSObject

+ (NSImage *)imageForGlyph: (TorrentGlyph)glyph size: (CGFloat)size;

@end
