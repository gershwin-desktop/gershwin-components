/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which icon a Windows program gets and what of it is shown; headless, no
   network. The pictures are PNG files without pixels, whose size is all that
   is looked at. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AGWindowsIcons.h"
#import "BTDownload.h"
#include <zlib.h>

static void addChunk(NSMutableData *file, const char *type, const uint8_t *bytes, uint8_t length)
{
  uint8_t head[] = { 0, 0, 0, length, (uint8_t)type[0], (uint8_t)type[1], (uint8_t)type[2], (uint8_t)type[3] };
  uLong sum = crc32(crc32(0, head + 4, 4), bytes, length);
  uint8_t tail[] = { (uint8_t)(sum >> 24), (uint8_t)(sum >> 16), (uint8_t)(sum >> 8), (uint8_t)sum };
  [file appendBytes: head length: sizeof(head)];
  [file appendBytes: bytes length: length];
  [file appendBytes: tail length: sizeof(tail)];
}

static NSData *picture(uint8_t width, uint8_t height)
{
  uint8_t size[] = { 0, 0, 0, width, 0, 0, 0, height, 8, 6, 0, 0, 0 };
  NSMutableData *file = [NSMutableData dataWithBytes: "\x89PNG\r\n\x1a\n" length: 8];
  addChunk(file, "IHDR", size, sizeof(size));
  addChunk(file, "IEND", (const uint8_t *)"", 0);
  return file;
}

/* A file with these pictures, the way a program keeps its icon. */
static NSData *iconFile(NSArray *pictures)
{
  uint8_t count = (uint8_t)[pictures count];
  uint8_t head[] = { 0, 0, 1, 0, count, 0 };
  NSMutableData *file = [NSMutableData dataWithBytes: head length: sizeof(head)];
  NSMutableData *body = [NSMutableData data];
  for (NSData *one in pictures)
    {
      uint8_t side = ((const uint8_t *)[one bytes])[19];
      uint8_t offset = (uint8_t)(6 + 16 * count + [body length]);
      uint8_t entry[] = { side, side, 0, 0, 1, 0, 32, 0, (uint8_t)[one length], 0, 0, 0, offset, 0, 0, 0 };
      [file appendBytes: entry length: sizeof(entry)];
      [body appendData: one];
    }
  [file appendData: body];
  return file;
}

int main(void)
{
  @autoreleasepool {
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  NSString *path = [dir stringByAppendingPathComponent: @"Icons.json"];
  NSString *rules = [dir stringByAppendingPathComponent: @"Rules.plist"];
  NSData *wrong = picture(200, 200);
  NSString *wrongSum = [BTDownload sha256OfData: wrong];
  [@{ @"RejectedPictures": @{ wrongSum: @{ @"Reason": @"The icon of another program",
                                                   @"RightFor": @"Other.Maker" } },
      @"RejectedMatches": @{ @"Animals.Whale": @"The icon of another program" } }
      writeToFile: rules atomically: YES];
  AGWindowsIcons *icons = [[[AGWindowsIcons alloc] initWithPath: path rulesPath: rules] autorelease];
  NSString *(^listed)(NSString *) = ^NSString *(NSString *identifier) {
    return [[[icons iconForIdentifier: identifier manifestURLString: nil sha256: nil] URL] absoluteString];
  };

  START_SET("choosing")
    [icons readForIdentifiers: @[ @"Acme.Pad" ]];
    PASS(listed(@"Acme.Pad") == nil, "without a list nothing is known");
    [@"[1, 2]" writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [icons readForIdentifiers: @[ @"Acme.Pad" ]];
    PASS(listed(@"Acme.Pad") == nil, "a list of another form counts for nothing");

    NSDictionary *packages = @{
      @"pad": @{ @"icon": @"https://a.example.org/pad.png", @"images": @[] },
      @"note-pad-pro": @{ @"icon": @"https://a.example.org/pro.png" },
      @"Winget.Acme.Editor": @{ @"icon": @"https://a.example.org/whole.png" },
      @"editor": @{ @"icon": @"https://a.example.org/short.png" },
      @"twice": @{ @"icon": @"https://a.example.org/twice.png" },
      @"whale": @{ @"icon": @"https://a.example.org/whale.png" },
      @"open": @{ @"icon": @"http://a.example.org/open.png" },
      @"empty": @{ @"icon": @"" },
      @"odd": @{ @"icon": @[] },
      @"odder": @"text",
      @"wide": @{ @"icon": @"https://upload.wikimedia.org/wikipedia/commons/thumb/0/0c/W.svg/1200px-W.svg.png" }
    };
    [[NSJSONSerialization dataWithJSONObject: @{ @"icons_and_screenshots": packages } options: 0 error: NULL]
        writeToFile: path atomically: YES];
    [icons readForIdentifiers: @[ @"Acme.Pad", @"Acme.Note_Pad.Pro", @"Acme.Editor", @"One.Twice", @"Two.Twice",
                                  @"Animals.Whale", @"A.Open", @"A.Empty", @"A.Odd", @"A.Odder", @"A.Wide",
                                  @"Pad" ]];
    PASS_EQUAL(listed(@"Acme.Pad"), @"https://a.example.org/pad.png", "a program is found by its short name");
    PASS_EQUAL(listed(@"Acme.Note_Pad.Pro"), @"https://a.example.org/pro.png", "which has one kind of separator");
    PASS_EQUAL(listed(@"Acme.Editor"), @"https://a.example.org/whole.png", "but first by its identifier");
    PASS(listed(@"One.Twice") == nil && listed(@"Two.Twice") == nil,
         "a short name of two programs is that of neither");
    PASS(listed(@"Animals.Whale") == nil, "a match known to be wrong is none");
    PASS(listed(@"A.Open") == nil && listed(@"A.Empty") == nil && listed(@"A.Odd") == nil
         && listed(@"A.Odder") == nil, "nor is anything but a secure address");
    PASS_EQUAL(listed(@"A.Wide"),
               @"https://upload.wikimedia.org/wikipedia/commons/thumb/0/0c/W.svg/250px-W.svg.png",
               "Wikimedia is asked for a width it has");

    NSString *own = @"https://b.example.org/own.ico";
    NSString *sum = [@"" stringByPaddingToLength: 64 withString: @"a" startingAtIndex: 0];
    PASS_EQUAL([[[icons iconForIdentifier: @"Acme.Pad" manifestURLString: own sha256: sum] URL] absoluteString],
               own, "the icon of the manifest comes first");
    PASS_EQUAL([[[icons iconForIdentifier: @"Acme.Pad" manifestURLString: own sha256: wrongSum] URL] absoluteString],
               @"https://a.example.org/pad.png", "unless it is known to be a wrong one");
    PASS(![icons refresh], "a list of today is not downloaded again");
  END_SET("choosing")

  START_SET("pictures")
    AGWindowsIcon *icon = [icons iconForIdentifier: @"Acme.Pad" manifestURLString: nil sha256: nil];
    PASS_EQUAL([icon pictureInData: picture(64, 64)], picture(64, 64), "a picture of 64 pixels is shown");
    PASS([icon pictureInData: picture(200, 63)] == nil, "a smaller one is not");
    PASS([icon pictureInData: wrong] == nil, "nor a rejected one");
    PASS_EQUAL([[icons iconForIdentifier: @"Other.Maker.Beta" manifestURLString: @"https://b.example.org/o.png"
                                  sha256: wrongSum] pictureInData: wrong], wrong,
               "but by the program it belongs to");
    NSMutableData *huge = [NSMutableData dataWithData: picture(64, 64)];
    [huge replaceBytesInRange: NSMakeRange(17, 1) withBytes: "\1"];
    PASS([icon pictureInData: huge] == nil, "nor one of 65000 pixels");
    PASS([icon pictureInData: [NSData data]] == nil
         && [icon pictureInData: [picture(64, 64) subdataWithRange: NSMakeRange(0, 20)]] == nil
         && [icon pictureInData: [@"<svg width=\"64\" height=\"64\"/>, which is text"
                                     dataUsingEncoding: NSUTF8StringEncoding]] == nil,
         "nor anything that is no picture");

    NSData *file = iconFile(@[ picture(32, 32), picture(48, 48), picture(16, 16) ]);
    icon = [icons iconForIdentifier: @"Acme.Pad" manifestURLString: @"https://b.example.org/own.ico"
                             sha256: [BTDownload sha256OfData: file]];
    PASS_EQUAL([icon pictureInData: file], picture(48, 48),
               "the largest picture of an icon file, if only of 48 pixels");
    PASS([icon pictureInData: iconFile(@[ picture(64, 64) ])] == nil, "but not of a file with another checksum");
    file = iconFile(@[ picture(32, 32) ]);
    icon = [icons iconForIdentifier: @"Acme.Pad" manifestURLString: @"https://b.example.org/own.ico"
                             sha256: [BTDownload sha256OfData: file]];
    PASS([icon pictureInData: file] == nil, "nor one of 32 pixels");
  END_SET("pictures")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  }
  return 0;
}
