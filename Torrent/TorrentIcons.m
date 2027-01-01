/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentIcons.h"

@implementation TorrentIcons

/* Coordinates below are for a 24 x 24 canvas. */
static NSBezierPath *Polygon(const CGFloat *points, NSUInteger count)
{
  NSBezierPath *path = [NSBezierPath bezierPath];

  [path moveToPoint: NSMakePoint(points[0], points[1])];
  for (NSUInteger index = 1; index < count; index++)
    {
      [path lineToPoint: NSMakePoint(points[2 * index], points[2 * index + 1])];
    }
  [path closePath];
  return path;
}

static void Fill(NSColor *color, NSBezierPath *path)
{
  [color set];
  [path fill];
}

static void Stroke(NSColor *color, CGFloat width, NSBezierPath *path)
{
  [color set];
  [path setLineWidth: width];
  [path stroke];
}

static void Page(void)
{
  const CGFloat sheet[] = { 4, 2, 4, 22, 15, 22, 20, 17, 20, 2 };
  const CGFloat fold[] = { 15, 22, 15, 17, 20, 17 };
  NSBezierPath *path = Polygon(sheet, 5);

  Fill([NSColor whiteColor], path);
  Stroke([NSColor darkGrayColor], 1, path);
  Fill([NSColor lightGrayColor], Polygon(fold, 3));
}

static void Draw(TorrentGlyph glyph)
{
  switch (glyph)
    {
    case TorrentGlyphFile:
      Page();
      break;
    }
}

+ (NSImage *)imageForGlyph: (TorrentGlyph)glyph size: (CGFloat)size
{
  NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(size, size)];

  [image lockFocus];
  NSAffineTransform *scale = [NSAffineTransform transform];
  [scale scaleBy: size / 24.0];
  [scale concat];
  Draw(glyph);
  [image unlockFocus];
  return image;
}

+ (NSImage *)folderImageWithSize: (CGFloat)size
{
  /* A copy, since the theme's image is shared by the whole program. */
  NSImage *image = [[NSImage imageNamed: @"common_Folder"] copy];

  [image setScalesWhenResized: YES];
  [image setSize: NSMakeSize(size, size)];
  return image;
}

+ (NSImage *)imageNamed: (NSString *)name size: (CGFloat)size
{
  NSString *path = [[NSBundle mainBundle] pathForResource: name ofType: @"png"];
  NSImage *image = [[NSImage alloc] initWithContentsOfFile: path];

  NSAssert1(image != nil, @"the icon %@ is missing from the application", name);
  /* Some are larger than shown, for screens with a scale factor. */
  [image setScalesWhenResized: YES];
  NSSize natural = [image size];
  [image setSize: NSMakeSize(size * natural.width / natural.height, size)];
  return image;
}

@end
