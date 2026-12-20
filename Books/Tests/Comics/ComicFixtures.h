/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ComicFixtures.h - the comic files the tests read, written by the test
 * itself with zlib and libarchive, so no Python and no archive programs
 * are needed: sample.cbz, sample.cbr (RAR5, stored files, written by hand),
 * zipinside.cbr (a ZIP named .cbr, as many are), sample.cb7, empty.cbz and
 * garbage.cbz. */

#import <Foundation/Foundation.h>
#include <archive.h>
#include <archive_entry.h>
#include <zlib.h>

/* A header, not a .m: gnustep-tests builds every .m here as a test. */

static void PutBig32(NSMutableData *data, uint32_t value)
{
  unsigned char b[4] = { value >> 24, value >> 16, value >> 8, value };
  [data appendBytes:b length:4];
}

static void PutLittle32(NSMutableData *data, uint32_t value)
{
  unsigned char b[4] = { value, value >> 8, value >> 16, value >> 24 };
  [data appendBytes:b length:4];
}

static uint32_t Crc(NSData *data)
{
  return (uint32_t)crc32(0, [data bytes], (uInt)[data length]);
}

static void PNGChunk(NSMutableData *png, const char *type, NSData *body)
{
  NSMutableData *typed = [NSMutableData dataWithBytes:type length:4];
  [typed appendData:body];
  PutBig32(png, (uint32_t)[body length]);
  [png appendData:typed];
  PutBig32(png, Crc(typed));
}

/* A plain coloured RGB picture. */
static NSData *PNG(int width, int height, unsigned char r, unsigned char g, unsigned char b)
{
  NSMutableData *raw = [NSMutableData data];
  for (int y = 0; y < height; y++)
    {
      unsigned char filter = 0;
      [raw appendBytes:&filter length:1];
      for (int x = 0; x < width; x++)
        {
          unsigned char pixel[3] = { r, g, b };
          [raw appendBytes:pixel length:3];
        }
    }
  uLongf packedLength = compressBound((uLong)[raw length]);
  NSMutableData *packed = [NSMutableData dataWithLength:packedLength];
  compress([packed mutableBytes], &packedLength, [raw bytes], (uLong)[raw length]);
  [packed setLength:packedLength];

  NSMutableData *header = [NSMutableData data];
  PutBig32(header, (uint32_t)width);
  PutBig32(header, (uint32_t)height);
  unsigned char rest[5] = { 8, 2, 0, 0, 0 };
  [header appendBytes:rest length:5];

  NSMutableData *png = [NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n" length:8];
  PNGChunk(png, "IHDR", header);
  PNGChunk(png, "IDAT", packed);
  PNGChunk(png, "IEND", [NSData data]);
  return png;
}

/* RAR5's variable-length integer. */
static void PutVint(NSMutableData *data, uint64_t value)
{
  do
    {
      unsigned char byte = value & 0x7f;
      value >>= 7;
      if (value != 0)
        {
          byte |= 0x80;
        }
      [data appendBytes:&byte length:1];
    }
  while (value != 0);
}

/* A header: CRC32 of size and body, the size, the body. */
static void PutRarHeader(NSMutableData *out, NSData *body)
{
  NSMutableData *header = [NSMutableData data];
  PutVint(header, [body length]);
  [header appendData:body];
  PutLittle32(out, Crc(header));
  [out appendData:header];
}

/* A RAR5 archive of stored files, which no free program writes. */
static NSData *RAR5(NSArray *files)
{
  NSMutableData *out = [NSMutableData dataWithBytes:"Rar!\x1a\x07\x01\x00" length:8];
  NSMutableData *main = [NSMutableData data];
  PutVint(main, 1);
  PutVint(main, 0);
  PutVint(main, 0);
  PutRarHeader(out, main);
  for (NSArray *file in files)
    {
      NSData *name = [file[0] dataUsingEncoding:NSUTF8StringEncoding];
      NSData *data = file[1];
      NSMutableData *body = [NSMutableData data];
      PutVint(body, 2);                  /* file header */
      PutVint(body, 0x2);                /* a data area follows */
      PutVint(body, [data length]);
      PutVint(body, 0x4);                /* the CRC32 is given */
      PutVint(body, [data length]);
      PutVint(body, 0100644);
      PutLittle32(body, Crc(data));
      PutVint(body, 0);                  /* stored */
      PutVint(body, 1);                  /* Unix */
      PutVint(body, [name length]);
      [body appendData:name];
      PutRarHeader(out, body);
      [out appendData:data];
    }
  NSMutableData *end = [NSMutableData data];
  PutVint(end, 5);
  PutVint(end, 0);
  PutVint(end, 0);
  PutRarHeader(out, end);
  return out;
}

/* A ZIP or 7z archive through libarchive's writer. */
static BOOL WriteArchive(NSString *path, NSArray *files, BOOL sevenZip, BOOL stored)
{
  struct archive *a = archive_write_new();
  if (sevenZip)
    {
      archive_write_set_format_7zip(a);
    }
  else
    {
      archive_write_set_format_zip(a);
      if (stored)
        {
          archive_write_set_options(a, "zip:compression=store");
        }
    }
  BOOL ok = archive_write_open_filename(a, [path fileSystemRepresentation]) == ARCHIVE_OK;
  for (NSArray *file in files)
    {
      if (!ok)
        {
          break;
        }
      NSData *data = file[1];
      struct archive_entry *entry = archive_entry_new();
      archive_entry_set_pathname(entry, [file[0] UTF8String]);
      archive_entry_set_size(entry, (la_int64_t)[data length]);
      archive_entry_set_filetype(entry, AE_IFREG);
      archive_entry_set_perm(entry, 0644);
      ok = archive_write_header(a, entry) == ARCHIVE_OK
        && archive_write_data(a, [data bytes], [data length]) == (la_ssize_t)[data length];
      archive_entry_free(entry);
    }
  ok = archive_write_close(a) == ARCHIVE_OK && ok;
  archive_write_free(a);
  return ok;
}

/* NO when a file could not be written. */
static BOOL ComicFixturesMake(NSString *directory)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL])
    {
      return NO;
    }
  NSArray *pages = @[ @[ @"page1.png", PNG(300, 450, 200, 40, 40) ],
                      @[ @"page10.png", PNG(300, 450, 40, 40, 200) ],
                      @[ @"page2.png", PNG(300, 450, 40, 160, 40) ],
                      @[ @"spread.png", PNG(600, 450, 200, 160, 40) ] ];
  NSData *junkBytes = [@"junk" dataUsingEncoding:NSUTF8StringEncoding];
  NSArray *junk = @[ @[ @"__MACOSX/._page1.png", junkBytes ], @[ @".hidden.png", junkBytes ],
                     @[ @"Thumbs.db", junkBytes ],
                     @[ @"ComicInfo.xml", [@"<ComicInfo><Title> Test Issue </Title></ComicInfo>"
                                             dataUsingEncoding:NSUTF8StringEncoding] ] ];
  NSArray *all = [pages arrayByAddingObjectsFromArray:junk];
  NSString *(^at)(NSString *) = ^NSString *(NSString *name) {
    return [directory stringByAppendingPathComponent:name];
  };
  NSMutableData *garbage = [NSMutableData data];
  for (int i = 0; i < 100; i++)
    {
      [garbage appendData:[@"not an archive" dataUsingEncoding:NSUTF8StringEncoding]];
    }
  [fm removeItemAtPath:at(@"sample.cb7") error:NULL];
  return WriteArchive(at(@"sample.cbz"), all, NO, NO)
    && [RAR5(all) writeToFile:at(@"sample.cbr") atomically:NO]
    && WriteArchive(at(@"zipinside.cbr"), pages, NO, YES)
    && WriteArchive(at(@"empty.cbz"), @[ @[ @"readme.txt", [@"no pages" dataUsingEncoding:NSUTF8StringEncoding] ] ],
                    NO, NO)
    && [garbage writeToFile:at(@"garbage.cbz") atomically:NO]
    && WriteArchive(at(@"sample.cb7"), pages, YES, NO);
}
