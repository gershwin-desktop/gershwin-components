/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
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

static void Folder(void)
{
  const CGFloat back[] = { 2, 5, 2, 19, 9, 19, 11, 16, 22, 16, 22, 5 };
  const CGFloat front[] = { 2, 5, 2, 13, 22, 13, 22, 5 };

  Fill([NSColor colorWithCalibratedRed: 0.76 green: 0.58 blue: 0.22 alpha: 1], Polygon(back, 6));
  Fill([NSColor colorWithCalibratedRed: 0.95 green: 0.76 blue: 0.35 alpha: 1], Polygon(front, 4));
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
  NSColor *ink = [NSColor colorWithCalibratedWhite: 0.25 alpha: 1];

  switch (glyph)
    {
    case TorrentGlyphOpen:
      Folder();
      break;
    case TorrentGlyphFolder:
      Folder();
      break;
    case TorrentGlyphOpenURL:
      {
        NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(3, 3, 18, 18)];
        Fill([NSColor colorWithCalibratedRed: 0.35 green: 0.62 blue: 0.92 alpha: 1], path);
        Stroke(ink, 1.2, path);
        Stroke(ink, 1.2, [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(8, 3, 8, 18)]);
        Stroke(ink, 1.2, [NSBezierPath bezierPathWithRect: NSMakeRect(3, 12, 18, 0)]);
      }
      break;
    case TorrentGlyphStart:
      {
        const CGFloat play[] = { 6, 3, 20, 12, 6, 21 };
        Fill([NSColor colorWithCalibratedRed: 0.18 green: 0.6 blue: 0.22 alpha: 1], Polygon(play, 3));
      }
      break;
    case TorrentGlyphPause:
      Fill(ink, [NSBezierPath bezierPathWithRect: NSMakeRect(6, 4, 4, 16)]);
      Fill(ink, [NSBezierPath bezierPathWithRect: NSMakeRect(14, 4, 4, 16)]);
      break;
    case TorrentGlyphRemove:
      {
        NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(3, 3, 18, 18)];
        Fill([NSColor colorWithCalibratedRed: 0.82 green: 0.2 blue: 0.18 alpha: 1], path);
        Fill([NSColor whiteColor], [NSBezierPath bezierPathWithRect: NSMakeRect(7, 10.5, 10, 3)]);
      }
      break;
    case TorrentGlyphProperties:
      {
        NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(3, 3, 18, 18)];
        Fill([NSColor colorWithCalibratedRed: 0.22 green: 0.45 blue: 0.8 alpha: 1], path);
        Fill([NSColor whiteColor], [NSBezierPath bezierPathWithRect: NSMakeRect(10.5, 6, 3, 8)]);
        Fill([NSColor whiteColor], [NSBezierPath bezierPathWithRect: NSMakeRect(10.5, 16, 3, 3)]);
      }
      break;
    case TorrentGlyphOptions:
      {
        NSBezierPath *teeth = [NSBezierPath bezierPath];
        for (int spoke = 0; spoke < 8; spoke++)
          {
            CGFloat angle = spoke * M_PI / 4;
            [teeth moveToPoint: NSMakePoint(12 + 5 * cos(angle), 12 + 5 * sin(angle))];
            [teeth lineToPoint: NSMakePoint(12 + 10 * cos(angle), 12 + 10 * sin(angle))];
          }
        Stroke(ink, 3.5, teeth);
        Stroke(ink, 3, [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(7, 7, 10, 10)]);
      }
      break;
    case TorrentGlyphTurtle:
      {
        Fill(ink, [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(5, 8, 12, 10)]);
        Fill(ink, [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(16, 11, 6, 5)]);
        Fill(ink, [NSBezierPath bezierPathWithRect: NSMakeRect(6, 5, 3, 5)]);
        Fill(ink, [NSBezierPath bezierPathWithRect: NSMakeRect(13, 5, 3, 5)]);
      }
      break;
    case TorrentGlyphNetwork:
      {
        const CGFloat down[] = { 3, 13, 11, 13, 7, 5 };
        const CGFloat up[] = { 13, 11, 21, 11, 17, 19 };
        Fill(ink, Polygon(down, 3));
        Fill(ink, Polygon(up, 3));
      }
      break;
    case TorrentGlyphFile:
      Page();
      break;
    case TorrentGlyphWarning:
      {
        const CGFloat triangle[] = { 12, 22, 23, 3, 1, 3 };
        Fill([NSColor colorWithCalibratedRed: 0.98 green: 0.75 blue: 0.1 alpha: 1], Polygon(triangle, 3));
        Fill([NSColor blackColor], [NSBezierPath bezierPathWithRect: NSMakeRect(11, 10, 2.5, 7)]);
        Fill([NSColor blackColor], [NSBezierPath bezierPathWithRect: NSMakeRect(11, 5.5, 2.5, 2.5)]);
      }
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

@end
