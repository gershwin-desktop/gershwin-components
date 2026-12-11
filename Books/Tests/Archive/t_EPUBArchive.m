/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_EPUBArchive.m - reading an EPUB's ZIP container in memory: stored and
 * deflated files, names that would leave the container, damaged and
 * missing data, and the paths of an open book.  Headless. */

#import <Foundation/Foundation.h>
#include <zlib.h>
#import "Testing.h"
#import "EPUBArchive.h"

static void put16(NSMutableData *d, uint16_t v)
{
  uint8_t b[2] = { (uint8_t)v, (uint8_t)(v >> 8) };
  [d appendBytes:b length:2];
}

static void put32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) };
  [d appendBytes:b length:4];
}

static NSData *deflateRaw(NSData *in)
{
  z_stream z;
  memset(&z, 0, sizeof(z));
  deflateInit2(&z, Z_BEST_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY);
  NSMutableData *out = [NSMutableData dataWithLength:deflateBound(&z, [in length])];
  z.next_in = (Bytef *)[in bytes];
  z.avail_in = (uInt)[in length];
  z.next_out = [out mutableBytes];
  z.avail_out = (uInt)[out length];
  deflate(&z, Z_FINISH);
  [out setLength:z.total_out];
  deflateEnd(&z);
  return out;
}

/* A ZIP file of the given names and contents; deflated when asked. */
static NSData *makeZip(NSArray *names, NSArray *contents, BOOL deflated)
{
  NSMutableData *zip = [NSMutableData data];
  NSMutableData *dir = [NSMutableData data];
  for (NSUInteger i = 0; i < [names count]; i++)
    {
      NSData *name = [names[i] dataUsingEncoding:NSUTF8StringEncoding];
      NSData *plain = contents[i];
      NSData *stored = deflated ? deflateRaw(plain) : plain;
      uint32_t crc = (uint32_t)crc32(0, [plain bytes], (uInt)[plain length]);
      uint32_t offset = (uint32_t)[zip length];
      put32(zip, 0x04034b50); put16(zip, 20); put16(zip, 0); put16(zip, deflated ? 8 : 0);
      put16(zip, 0); put16(zip, 0); put32(zip, crc);
      put32(zip, (uint32_t)[stored length]); put32(zip, (uint32_t)[plain length]);
      put16(zip, (uint16_t)[name length]); put16(zip, 0);
      [zip appendData:name];
      [zip appendData:stored];

      put32(dir, 0x02014b50); put16(dir, 20); put16(dir, 20); put16(dir, 0);
      put16(dir, deflated ? 8 : 0); put16(dir, 0); put16(dir, 0); put32(dir, crc);
      put32(dir, (uint32_t)[stored length]); put32(dir, (uint32_t)[plain length]);
      put16(dir, (uint16_t)[name length]); put16(dir, 0); put16(dir, 0);
      put16(dir, 0); put16(dir, 0); put32(dir, 0); put32(dir, offset);
      [dir appendData:name];
    }
  uint32_t dirOffset = (uint32_t)[zip length];
  [zip appendData:dir];
  put32(zip, 0x06054b50); put16(zip, 0); put16(zip, 0);
  put16(zip, (uint16_t)[names count]); put16(zip, (uint16_t)[names count]);
  put32(zip, (uint32_t)[dir length]); put32(zip, dirOffset); put16(zip, 0);
  return zip;
}

static NSData *utf8(NSString *s)
{
  return [s dataUsingEncoding:NSUTF8StringEncoding];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *chapter = [@"" stringByPaddingToLength:5000 withString:@"Call me reader. " startingAtIndex:0];
  NSArray *names = @[@"mimetype", @"META-INF/container.xml", @"OEBPS/ch1.xhtml"];
  NSArray *contents = @[utf8(@"application/epub+zip"), utf8(@"<container/>"), utf8(chapter)];

  /* Stored and deflated files read back the same */
  for (int deflated = 0; deflated <= 1; deflated++)
    {
      NSError *err = nil;
      EPUBArchive *a = [EPUBArchive archiveWithData:makeZip(names, contents, deflated) error:&err];
      PASS(a != nil && err == nil, "a %s container opens", deflated ? "deflated" : "stored");
      PASS([[a paths] count] == 3, "every file is listed");
      PASS_EQUAL([a dataForPath:@"OEBPS/ch1.xhtml"], utf8(chapter), "a chapter reads back whole");
      PASS_EQUAL([a dataForPath:@"./META-INF/container.xml"], utf8(@"<container/>"),
                 "a leading ./ names the same file");
      PASS([a dataForPath:@"OEBPS/missing.xhtml"] == nil, "a missing file reads as nil");
      PASS([a hasPath:@"OEBPS/ch1.xhtml"] && ![a hasPath:@"OEBPS"], "hasPath knows files, not folders");
    }

  /* Names that would leave the container are refused outright */
  {
    NSArray *bad = @[@"../escape.txt", @"/etc/passwd", @"OEBPS/../../x", @"OEBPS\\..\\x"];
    for (NSString *name in bad)
      {
        NSError *err = nil;
        EPUBArchive *a = [EPUBArchive archiveWithData:makeZip(@[name], @[utf8(@"x")], NO) error:&err];
        PASS(a == nil && err != nil, "the name %s is refused", [name UTF8String]);
      }
  }

  /* Not a ZIP file, or cut short */
  {
    PASS([EPUBArchive archiveWithData:utf8(@"just some text, not a container at all") error:NULL] == nil,
         "text is not a container");
    NSData *zip = makeZip(names, contents, YES);
    PASS([EPUBArchive archiveWithData:[zip subdataWithRange:NSMakeRange(0, [zip length] / 2)] error:NULL] == nil,
         "half a container does not open");
  }

  /* A damaged file inside reads as nil instead of returning garbage */
  {
    NSMutableData *zip = [makeZip(names, contents, YES) mutableCopy];
    EPUBArchive *a = [EPUBArchive archiveWithData:zip error:NULL];
    NSData *good = [a dataForPath:@"OEBPS/ch1.xhtml"];
    /* Overwrite the start of the last file's deflated data */
    NSRange r = [zip rangeOfData:utf8(@"OEBPS/ch1.xhtml") options:0 range:NSMakeRange(0, [zip length])];
    uint8_t junk[8] = { 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };
    [zip replaceBytesInRange:NSMakeRange(NSMaxRange(r), 8) withBytes:junk];
    EPUBArchive *b = [EPUBArchive archiveWithData:zip error:NULL];
    PASS(good != nil && b != nil && [b dataForPath:@"OEBPS/ch1.xhtml"] == nil,
         "damaged deflate data reads as nil");
  }

  /* A size field that claims more than the data holds is not trusted */
  {
    NSMutableData *zip = [makeZip(@[@"a.txt"], @[utf8(@"hello")], NO) mutableCopy];
    /* The directory's uncompressed size: 24 bytes into the central header */
    NSRange dirStart = [zip rangeOfData:[NSData dataWithBytes:"PK\x01\x02" length:4]
                                options:0 range:NSMakeRange(0, [zip length])];
    uint8_t huge[4] = { 0xff, 0xff, 0xff, 0x7f };
    [zip replaceBytesInRange:NSMakeRange(dirStart.location + 24, 4) withBytes:huge];
    EPUBArchive *a = [EPUBArchive archiveWithData:zip error:NULL];
    PASS([a dataForPath:@"a.txt"] == nil, "an entry claiming 2 GB is not inflated");
  }

  /* An open book's files answer below its root, other paths from disk */
  {
    EPUBArchive *a = [EPUBArchive archiveWithData:makeZip(names, contents, YES) error:NULL];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"epub-t_EPUBArchive"];
    [a registerAtRoot:root];
    NSString *path = [root stringByAppendingPathComponent:@"OEBPS/ch1.xhtml"];
    PASS_EQUAL(EPUBContentData(path), utf8(chapter), "a path below the root reads from the archive");
    PASS(EPUBContentExists(path), "and exists");
    PASS(![[NSFileManager defaultManager] fileExistsAtPath:root], "though nothing is on disk");
    NSString *own = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_EPUBArchive-plain.txt"];
    [utf8(@"on disk") writeToFile:own atomically:YES];
    PASS_EQUAL(EPUBContentData(own), utf8(@"on disk"), "other paths read from disk");
    [[NSFileManager defaultManager] removeItemAtPath:own error:NULL];
    [a unregister];
    PASS(EPUBContentData(path) == nil && !EPUBContentExists(path), "a closed book's files are gone");
  }

  [pool release];
  return 0;
}
