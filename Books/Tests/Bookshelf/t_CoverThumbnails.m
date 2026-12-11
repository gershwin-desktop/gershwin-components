/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BookCoverThumbnails.h"

// A picture of one color, 8 or 16 bits per sample, with or without alpha
static NSBitmapImageRep *Filled(NSInteger w, NSInteger h, NSInteger bps, BOOL alpha,
                                const unsigned char rgba[4])
{
  NSInteger spp = alpha ? 4 : 3;
  NSInteger bytes = bps / 8;
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
      initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:bps
               samplesPerPixel:spp hasAlpha:alpha isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                  bitmapFormat:(alpha ? NSAlphaNonpremultipliedBitmapFormat : 0)
                   bytesPerRow:w * spp * bytes bitsPerPixel:spp * bps] autorelease];
  unsigned char *p = [rep bitmapData];
  for (NSInteger i = 0; i < w * h; i++)
    {
      for (NSInteger c = 0; c < spp; c++)
        {
          // 16 bit samples big endian: the value's byte first, then a
          // low byte that must not count
          p[(i * spp + c) * bytes] = rgba[c];
          if (bytes == 2)
            {
              p[(i * spp + c) * bytes + 1] = 0xEE;
            }
        }
    }
  return rep;
}

static BOOL PixelIs(NSBitmapImageRep *rep, NSInteger x, NSInteger y, int r, int g, int b)
{
  const unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * ([rep bitsPerPixel] / 8);
  return abs(p[0] - r) <= 1 && abs(p[1] - g) <= 1 && abs(p[2] - b) <= 1;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSSize shelf = NSMakeSize(208, 300);
  const unsigned char rust[4] = { 180, 90, 40, 255 };

  /* A tall cover shrinks to fit, keeping its proportions and its color */
  {
    NSBitmapImageRep *t = [BookCoverThumbnails thumbnailOfRep:Filled(600, 900, 8, NO, rust) fittingPixels:shelf];
    PASS(t != nil, "an 8 bit cover is scaled");
    PASS([t pixelsWide] == 200 && [t pixelsHigh] == 300, "it fits the shelf's size in proportion");
    PASS([t bitsPerSample] == 8 && ![t hasAlpha], "it has 8 bit color samples and no alpha");
    PASS(PixelIs(t, 0, 0, 180, 90, 40) && PixelIs(t, 199, 299, 180, 90, 40), "its color stays the same");
  }

  /* Covers stored with 16 bit samples, as many PNG files are */
  {
    NSBitmapImageRep *t = [BookCoverThumbnails thumbnailOfRep:Filled(600, 800, 16, YES, rust) fittingPixels:shelf];
    PASS(t != nil, "a 16 bit cover is scaled");
    PASS([t pixelsWide] == 208 && [t pixelsHigh] == 277, "a wide cover is limited by the width");
    PASS([t bitsPerSample] == 8 && [t hasAlpha], "it keeps its alpha, in 8 bit samples");
    PASS(PixelIs(t, 100, 100, 180, 90, 40), "only the high byte of each sample counts");
  }

  /* A cover smaller than the shelf draws it is not enlarged */
  {
    NSBitmapImageRep *t = [BookCoverThumbnails thumbnailOfRep:Filled(50, 70, 8, NO, rust) fittingPixels:shelf];
    PASS([t pixelsWide] == 50 && [t pixelsHigh] == 70, "a small cover keeps its size");
  }

  /* Fine detail averages out rather than picking every other pixel */
  {
    const unsigned char black[4] = { 0, 0, 0, 255 };
    NSBitmapImageRep *src = Filled(400, 400, 8, NO, black);
    unsigned char *p = [src bitmapData];
    for (NSInteger y = 0; y < 400; y++)
      {
        for (NSInteger x = 0; x < 400; x += 2)
          {
            memset(p + (y * 400 + x) * 3, 255, 3);
          }
      }
    NSBitmapImageRep *t = [BookCoverThumbnails thumbnailOfRep:src fittingPixels:NSMakeSize(100, 100)];
    PASS(PixelIs(t, 50, 50, 128, 128, 128), "black and white stripes become gray");
  }

  /* Layouts it does not read are left to the caller */
  {
    NSBitmapImageRep *planar = [[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:10 pixelsHigh:10 bitsPerSample:8 samplesPerPixel:3
                        hasAlpha:NO isPlanar:YES colorSpaceName:NSDeviceRGBColorSpace
                     bytesPerRow:10 bitsPerPixel:8] autorelease];
    PASS([BookCoverThumbnails thumbnailOfRep:planar fittingPixels:shelf] == nil, "planar data is declined");
    PASS([BookCoverThumbnails thumbnailOfRep:nil fittingPixels:shelf] == nil, "no picture gives no thumbnail");
  }

  /* Each cover's copy has a name of its own, made from its whole path */
  {
    NSString *a = [BookCoverThumbnails thumbnailPathForCoverPath:@"/a/cover.png" inDirectory:@"/kept"];
    NSString *b = [BookCoverThumbnails thumbnailPathForCoverPath:@"/b/cover.png" inDirectory:@"/kept"];
    PASS([a hasPrefix:@"/kept/"] && [[a pathExtension] isEqual:@"png"], "the copy is a PNG file in the directory");
    PASS(![a isEqual:b], "covers with the same file name get different copies");
    PASS([a isEqual:[BookCoverThumbnails thumbnailPathForCoverPath:@"/a/cover.png" inDirectory:@"/kept"]],
         "the same cover always maps to the same copy");
  }

  /* The copy on disk is made once and used until the cover changes */
  {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_CoverThumbnails-%d", (int)getpid()]];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *cover = [dir stringByAppendingPathComponent:@"cover.png"];
    [[Filled(600, 900, 8, NO, rust) representationUsingType:NSPNGFileType properties:@{}]
        writeToFile:cover atomically:YES];
    NSString *kept = [BookCoverThumbnails thumbnailPathForCoverPath:cover inDirectory:dir];

    NSBitmapImageRep *t = [BookCoverThumbnails thumbnailForCoverAtPath:cover cacheDirectory:dir fittingPixels:shelf];
    PASS(t != nil && [t pixelsHigh] == 300, "a cover is scaled the first time");
    PASS([fm fileExistsAtPath:kept], "and its copy is kept on disk");

    // A different picture in the kept copy shows whether it is read back
    const unsigned char blue[4] = { 20, 40, 200, 255 };
    [[Filled(20, 30, 8, NO, blue) representationUsingType:NSPNGFileType properties:@{}]
        writeToFile:kept atomically:YES];
    t = [BookCoverThumbnails thumbnailForCoverAtPath:cover cacheDirectory:dir fittingPixels:shelf];
    PASS([t pixelsWide] == 20 && PixelIs(t, 5, 5, 20, 40, 200), "the kept copy is used the next time");

    [fm setAttributes:@{ NSFileModificationDate: [NSDate dateWithTimeIntervalSinceNow:60] }
         ofItemAtPath:cover error:NULL];
    t = [BookCoverThumbnails thumbnailForCoverAtPath:cover cacheDirectory:dir fittingPixels:shelf];
    PASS([t pixelsHigh] == 300 && PixelIs(t, 5, 5, 180, 90, 40), "a newer cover replaces the kept copy");

    PASS([BookCoverThumbnails thumbnailForCoverAtPath:[dir stringByAppendingPathComponent:@"none.png"]
                                       cacheDirectory:dir fittingPixels:shelf] == nil,
         "a missing cover gives no thumbnail");
    [fm removeItemAtPath:dir error:NULL];
  }

  [arp release];
  return 0;
}
