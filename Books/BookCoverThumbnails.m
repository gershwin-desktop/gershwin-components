/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BookCoverThumbnails.h"
#include <math.h>

@implementation BookCoverThumbnails

+ (NSBitmapImageRep *)thumbnailOfRep:(NSBitmapImageRep *)rep fittingPixels:(NSSize)max
{
  NSInteger sw = [rep pixelsWide];
  NSInteger sh = [rep pixelsHigh];
  NSInteger spp = [rep samplesPerPixel];
  NSInteger bps = [rep bitsPerSample];
  if (rep == nil || sw <= 0 || sh <= 0 || [rep isPlanar] || (bps != 8 && bps != 16)
      || spp < 1 || spp > 4 || ([rep bitmapFormat] & NSAlphaFirstBitmapFormat)
      || max.width < 1.0 || max.height < 1.0)
    {
      return nil;
    }
  CGFloat scale = MIN(1.0, MIN(max.width / (CGFloat)sw, max.height / (CGFloat)sh));
  NSInteger dw = MAX(1, (NSInteger)floor((CGFloat)sw * scale));
  NSInteger dh = MAX(1, (NSInteger)floor((CGFloat)sh * scale));
  BOOL alpha = [rep hasAlpha];
  // Gray covers become color ones: the shelf composites them the same way
  NSInteger color = alpha ? spp - 1 : spp;
  NSInteger dspp = alpha ? 4 : 3;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc]
      initWithBitmapDataPlanes:NULL
                    pixelsWide:dw
                    pixelsHigh:dh
                 bitsPerSample:8
               samplesPerPixel:dspp
                      hasAlpha:alpha
                      isPlanar:NO
                colorSpaceName:NSDeviceRGBColorSpace
                  bitmapFormat:([rep bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat)
                   bytesPerRow:dw * dspp
                  bitsPerPixel:dspp * 8];
  const unsigned char *src = [rep bitmapData];
  unsigned char *dst = [out bitmapData];
  NSInteger srcRow = [rep bytesPerRow];
  NSInteger srcPixel = [rep bitsPerPixel] / 8;
  NSInteger bytesPerSample = bps / 8;
  // Of a 16 bit sample only its high byte counts for a thumbnail; files
  // store it first unless the layout says otherwise
  NSInteger high = (bps == 16 && ([rep bitmapFormat] & NS16BitLittleEndianBitmapFormat)) ? 1 : 0;
  if (src == NULL || dst == NULL || srcPixel < spp * bytesPerSample)
    {
      return nil;
    }
  for (NSInteger y = 0; y < dh; y++)
    {
      // Each target pixel averages the block of source pixels it covers,
      // which keeps fine print and lines from shimmering as nearest
      // neighbors would
      NSInteger y0 = y * sh / dh;
      NSInteger y1 = MAX(y0 + 1, (y + 1) * sh / dh);
      for (NSInteger x = 0; x < dw; x++)
        {
          NSInteger x0 = x * sw / dw;
          NSInteger x1 = MAX(x0 + 1, (x + 1) * sw / dw);
          unsigned long sum[4] = { 0, 0, 0, 0 };
          for (NSInteger sy = y0; sy < y1; sy++)
            {
              const unsigned char *p = src + sy * srcRow + x0 * srcPixel;
              for (NSInteger sx = x0; sx < x1; sx++, p += srcPixel)
                {
                  for (NSInteger c = 0; c < spp; c++)
                    {
                      sum[c] += p[c * bytesPerSample + high];
                    }
                }
            }
          unsigned long n = (unsigned long)((y1 - y0) * (x1 - x0));
          unsigned char *q = dst + (y * dw + x) * dspp;
          for (NSInteger c = 0; c < 3; c++)
            {
              q[c] = (unsigned char)((sum[color == 1 ? 0 : c] + n / 2) / n);
            }
          if (alpha)
            {
              q[3] = (unsigned char)((sum[spp - 1] + n / 2) / n);
            }
        }
    }
  return out;
}

+ (NSString *)thumbnailPathForCoverPath:(NSString *)path inDirectory:(NSString *)dir
{
  // FNV-1a over the whole path
  uint64_t h = 1469598103934665603ULL;
  const char *s = [path fileSystemRepresentation];
  for (; s != NULL && *s != '\0'; s++)
    {
      h ^= (unsigned char)*s;
      h *= 1099511628211ULL;
    }
  return [dir stringByAppendingPathComponent:
      [NSString stringWithFormat:@"%016llx.png", (unsigned long long)h]];
}

+ (NSBitmapImageRep *)thumbnailForCoverAtPath:(NSString *)path
                               cacheDirectory:(NSString *)dir
                                fittingPixels:(NSSize)max
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *thumbPath = [self thumbnailPathForCoverPath:path inDirectory:dir];
  NSDate *coverDate = [[fm attributesOfItemAtPath:path error:NULL] fileModificationDate];
  NSDate *thumbDate = [[fm attributesOfItemAtPath:thumbPath error:NULL] fileModificationDate];
  if (coverDate == nil)
    {
      return nil;
    }
  if (thumbDate != nil && [thumbDate compare:coverDate] != NSOrderedAscending)
    {
      NSData *data = [NSData dataWithContentsOfFile:thumbPath];
      NSBitmapImageRep *kept = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
      if (kept != nil)
        {
          return kept;
        }
    }
  NSData *data = [NSData dataWithContentsOfFile:path];
  NSBitmapImageRep *full = data ? [NSBitmapImageRep imageRepWithData:data] : nil;
  NSBitmapImageRep *thumb = [self thumbnailOfRep:full fittingPixels:max];
  if (thumb != nil)
    {
      [[thumb representationUsingType:NSPNGFileType properties:@{}] writeToFile:thumbPath atomically:YES];
    }
  return thumb;
}

+ (NSString *)defaultCacheDirectory
{
  NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
  NSString *base = [dirs firstObject] ?: NSTemporaryDirectory();
  NSString *dir = [[base stringByAppendingPathComponent:@"Books"] stringByAppendingPathComponent:@"Shelf Covers"];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                             attributes:nil error:NULL];
  return dir;
}

@end
