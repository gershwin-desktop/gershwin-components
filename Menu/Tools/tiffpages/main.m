/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * tiffpages OUT.tiff PAGE.png DPI [PAGE.png DPI ...]
 *
 * Build-time helper of Menu, never installed: joins the PNG pages that
 * svgconvert renders from one status item SVG into one multi-page TIFF, each
 * page tagged with its own resolution, so that NSImage picks the sharp bitmap
 * for GSScaleFactor 1 and 2. svgconvert only writes PNG, and the build must
 * not depend on an external image converter for this step.
 *
 * libtiff is used for writing because -[NSBitmapImageRep
 * TIFFRepresentation...] leaves out the resolution tags of a 72 dpi page;
 * every page here carries its resolution explicitly. Samples are stored with
 * associated alpha, which is what NSBitmapImageRep reads fastest.
 */

#import <AppKit/AppKit.h>
#include <tiffio.h>

static int fail(NSString *message)
{
  fprintf(stderr, "tiffpages: %s\n", [message UTF8String]);
  return 1;
}

int main(int argc, const char *argv[])
{
  @autoreleasepool
    {
      if (argc < 4 || (argc - 2) % 2 != 0)
        {
          return fail(@"usage: tiffpages OUT.tiff PAGE.png DPI [PAGE.png DPI ...]");
        }

      NSString *outPath = [NSString stringWithUTF8String: argv[1]];
      NSString *tmpPath = [outPath stringByAppendingString: @".tmp"];
      uint16_t pageCount = (uint16_t)((argc - 2) / 2);
      TIFF *tiff = TIFFOpen([tmpPath fileSystemRepresentation], "w");

      if (tiff == NULL)
        {
          return fail([NSString stringWithFormat: @"cannot create %@", tmpPath]);
        }

      for (uint16_t page = 0; page < pageCount; page++)
        {
          NSString *pngPath = [NSString stringWithUTF8String: argv[2 + page * 2]];
          int dpi = atoi(argv[3 + page * 2]);
          NSData *data = [NSData dataWithContentsOfFile: pngPath];
          NSBitmapImageRep *rep = data ? [NSBitmapImageRep imageRepWithData: data] : nil;

          if (rep == nil)
            {
              TIFFClose(tiff);
              unlink([tmpPath fileSystemRepresentation]);
              return fail([NSString stringWithFormat: @"cannot read %@", pngPath]);
            }
          // svgconvert writes 8-bit RGBA; anything else means the renderer
          // changed and the pixel layout below would be wrong.
          if (dpi <= 0 || [rep bitsPerSample] != 8 || [rep samplesPerPixel] != 4
              || [rep isPlanar] || ![rep hasAlpha]
              || ([rep bitmapFormat] & NSAlphaFirstBitmapFormat))
            {
              TIFFClose(tiff);
              unlink([tmpPath fileSystemRepresentation]);
              return fail([NSString stringWithFormat:
                @"%@ is not 8-bit RGBA, or DPI %d is invalid", pngPath, dpi]);
            }

          uint32_t width = (uint32_t)[rep pixelsWide];
          uint32_t height = (uint32_t)[rep pixelsHigh];
          NSInteger rowBytes = [rep bytesPerRow];
          const unsigned char *pixels = [rep bitmapData];
          BOOL premultiplied = !([rep bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat);
          uint16_t extra = EXTRASAMPLE_ASSOCALPHA;
          NSMutableData *row = [NSMutableData dataWithLength: width * 4];

          TIFFSetField(tiff, TIFFTAG_SUBFILETYPE, FILETYPE_PAGE);
          TIFFSetField(tiff, TIFFTAG_PAGENUMBER, page, pageCount);
          TIFFSetField(tiff, TIFFTAG_IMAGEWIDTH, width);
          TIFFSetField(tiff, TIFFTAG_IMAGELENGTH, height);
          TIFFSetField(tiff, TIFFTAG_BITSPERSAMPLE, 8);
          TIFFSetField(tiff, TIFFTAG_SAMPLESPERPIXEL, 4);
          TIFFSetField(tiff, TIFFTAG_EXTRASAMPLES, 1, &extra);
          TIFFSetField(tiff, TIFFTAG_PHOTOMETRIC, PHOTOMETRIC_RGB);
          TIFFSetField(tiff, TIFFTAG_PLANARCONFIG, PLANARCONFIG_CONTIG);
          TIFFSetField(tiff, TIFFTAG_ORIENTATION, ORIENTATION_TOPLEFT);
          TIFFSetField(tiff, TIFFTAG_COMPRESSION, COMPRESSION_LZW);
          TIFFSetField(tiff, TIFFTAG_PREDICTOR, PREDICTOR_HORIZONTAL);
          TIFFSetField(tiff, TIFFTAG_ROWSPERSTRIP, height);
          TIFFSetField(tiff, TIFFTAG_RESOLUTIONUNIT, RESUNIT_INCH);
          TIFFSetField(tiff, TIFFTAG_XRESOLUTION, (float)dpi);
          TIFFSetField(tiff, TIFFTAG_YRESOLUTION, (float)dpi);

          for (uint32_t y = 0; y < height; y++)
            {
              const unsigned char *src = pixels + y * rowBytes;
              unsigned char *dst = [row mutableBytes];

              for (uint32_t x = 0; x < width * 4; x += 4)
                {
                  unsigned int a = src[x + 3];

                  for (int c = 0; c < 3; c++)
                    {
                      dst[x + c] = premultiplied
                        ? src[x + c] : (unsigned char)((src[x + c] * a + 127) / 255);
                    }
                  dst[x + 3] = (unsigned char)a;
                }
              if (TIFFWriteScanline(tiff, dst, y, 0) < 0)
                {
                  TIFFClose(tiff);
                  unlink([tmpPath fileSystemRepresentation]);
                  return fail([NSString stringWithFormat: @"cannot write %@", tmpPath]);
                }
            }
          if (!TIFFWriteDirectory(tiff))
            {
              TIFFClose(tiff);
              unlink([tmpPath fileSystemRepresentation]);
              return fail([NSString stringWithFormat: @"cannot write %@", tmpPath]);
            }
        }
      TIFFClose(tiff);
      // Renamed into place so an interrupted build never leaves a truncated
      // TIFF that make would consider up to date.
      if (rename([tmpPath fileSystemRepresentation], [outPath fileSystemRepresentation]) != 0)
        {
          unlink([tmpPath fileSystemRepresentation]);
          return fail([NSString stringWithFormat: @"cannot create %@", outPath]);
        }
    }
  return 0;
}
