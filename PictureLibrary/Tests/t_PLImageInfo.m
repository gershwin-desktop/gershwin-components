/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLImageInfo.m - what a picture file says about itself: the size
 * from the JPEG frame, PNG and GIF headers, and the EXIF block of a
 * JPEG in either byte order (date taken, camera, orientation, exposure),
 * read without decoding.  Damaged blocks are survived.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLImageInfo.h"

/* A TIFF structure built by hand, in either byte order */
typedef struct {
  NSMutableData *d;
  BOOL big;
} Tiff;

static void put(Tiff *t, uint32_t v, int size)
{
  uint8_t b[4];
  int i;
  for (i = 0; i < size; i++)
    {
      b[i] = t->big ? (v >> (8 * (size - 1 - i))) & 0xff : (v >> (8 * i)) & 0xff;
    }
  [t->d appendBytes: b length: size];
}

static void putAt(Tiff *t, NSUInteger at, uint32_t v, int size)
{
  uint8_t *b = (uint8_t *)[t->d mutableBytes] + at;
  int i;
  for (i = 0; i < size; i++)
    {
      b[i] = t->big ? (v >> (8 * (size - 1 - i))) & 0xff : (v >> (8 * i)) & 0xff;
    }
}

/* An EXIF TIFF block: IFD0 with make, model, orientation and a pointer
 * to the EXIF IFD with the date taken, exposure, f-number, ISO and
 * focal length. */
static NSData *exifBlock(BOOL big, int orientation, const char *date)
{
  Tiff t = { [NSMutableData data], big };
  [t.d appendBytes: big ? "MM" : "II" length: 2];
  put(&t, 42, 2);
  put(&t, 8, 4);
  /* IFD0 at 8: 4 entries */
  NSUInteger ifd0 = [t.d length];
  put(&t, 4, 2);
  NSUInteger makeEntry = [t.d length];
  put(&t, 0x010F, 2); put(&t, 2, 2); put(&t, 6, 4); put(&t, 0, 4);
  NSUInteger modelEntry = [t.d length];
  put(&t, 0x0110, 2); put(&t, 2, 2); put(&t, 10, 4); put(&t, 0, 4);
  put(&t, 0x0112, 2); put(&t, 3, 2); put(&t, 1, 4); put(&t, orientation, 2); put(&t, 0, 2);
  NSUInteger exifEntry = [t.d length];
  put(&t, 0x8769, 2); put(&t, 4, 2); put(&t, 1, 4); put(&t, 0, 4);
  put(&t, 0, 4);  /* no next IFD */
  (void)ifd0;
  /* Values */
  putAt(&t, makeEntry + 8, (uint32_t)[t.d length], 4);
  [t.d appendBytes: "Lumen" length: 6];
  putAt(&t, modelEntry + 8, (uint32_t)[t.d length], 4);
  [t.d appendBytes: "Lumen X10" length: 10];
  /* EXIF IFD */
  putAt(&t, exifEntry + 8, (uint32_t)[t.d length], 4);
  put(&t, 5, 2);
  NSUInteger dateEntry = [t.d length];
  put(&t, 0x9003, 2); put(&t, 2, 2); put(&t, 20, 4); put(&t, 0, 4);
  NSUInteger exposureEntry = [t.d length];
  put(&t, 0x829A, 2); put(&t, 5, 2); put(&t, 1, 4); put(&t, 0, 4);
  NSUInteger fEntry = [t.d length];
  put(&t, 0x829D, 2); put(&t, 5, 2); put(&t, 1, 4); put(&t, 0, 4);
  put(&t, 0x8827, 2); put(&t, 3, 2); put(&t, 1, 4); put(&t, 200, 2); put(&t, 0, 2);
  NSUInteger focalEntry = [t.d length];
  put(&t, 0x920A, 2); put(&t, 5, 2); put(&t, 1, 4); put(&t, 0, 4);
  put(&t, 0, 4);
  putAt(&t, dateEntry + 8, (uint32_t)[t.d length], 4);
  [t.d appendBytes: date length: 20];
  putAt(&t, exposureEntry + 8, (uint32_t)[t.d length], 4);
  put(&t, 1, 4); put(&t, 125, 4);
  putAt(&t, fEntry + 8, (uint32_t)[t.d length], 4);
  put(&t, 28, 4); put(&t, 10, 4);
  putAt(&t, focalEntry + 8, (uint32_t)[t.d length], 4);
  put(&t, 35, 4); put(&t, 1, 4);
  return t.d;
}

static void segment(NSMutableData *jpeg, uint8_t marker, NSData *body)
{
  uint8_t head[4] = { 0xFF, marker, (([body length] + 2) >> 8) & 0xff, ([body length] + 2) & 0xff };
  [jpeg appendBytes: head length: 4];
  [jpeg appendData: body];
}

static NSData *jpeg(NSData *exif, int width, int height)
{
  NSMutableData *j = [NSMutableData dataWithBytes: "\xFF\xD8" length: 2];
  segment(j, 0xE0, [NSData dataWithBytes: "JFIF\0\1\1\0\0\1\0\1\0\0" length: 14]);
  if (exif != nil)
    {
      NSMutableData *app1 = [NSMutableData dataWithBytes: "Exif\0\0" length: 6];
      [app1 appendData: exif];
      segment(j, 0xE1, app1);
    }
  segment(j, 0xDB, [NSMutableData dataWithLength: 65]);
  uint8_t sof[15] = { 8, (height >> 8) & 0xff, height & 0xff, (width >> 8) & 0xff, width & 0xff, 3,
                      1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1 };
  segment(j, 0xC0, [NSData dataWithBytes: sof length: 15]);
  segment(j, 0xDA, [NSMutableData dataWithLength: 10]);
  [j appendBytes: "\x12\x34\xFF\xD9" length: 4];
  return j;
}

static NSDate *localDate(int y, int m, int d, int h, int min, int s)
{
  NSDateComponents *c = [[NSDateComponents new] autorelease];
  [c setYear: y]; [c setMonth: m]; [c setDay: d];
  [c setHour: h]; [c setMinute: min]; [c setSecond: s];
  NSCalendar *cal = [[[NSCalendar alloc] initWithCalendarIdentifier: NSGregorianCalendar] autorelease];
  [cal setTimeZone: [NSTimeZone defaultTimeZone]];
  return [cal dateFromComponents: c];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneWithName: @"Europe/Berlin"]];

  START_SET("JPEG with EXIF, little-endian")
    PLImageInfo *info = [PLImageInfo infoWithData: jpeg(exifBlock(NO, 6, "2024:06:01 14:30:05"), 4000, 3000)];
    PASS_EQUAL(info.format, @"JPEG", "a JPEG");
    PASS(info.pixelWidth == 4000 && info.pixelHeight == 3000, "its size from the frame header");
    PASS(info.orientation == 6, "turned a quarter clockwise");
    PASS([info uprightWidth] == 3000 && [info uprightHeight] == 4000, "so upright it stands tall");
    PASS_EQUAL(info.dateTaken, localDate(2024, 6, 1, 14, 30, 5), "taken when the camera said, local time");
    PASS_EQUAL(info.cameraMake, @"Lumen", "the maker");
    PASS_EQUAL(info.cameraModel, @"Lumen X10", "the model");
    PASS_EQUAL([info cameraName], @"Lumen X10", "named once when the model repeats the maker");
    PASS(info.iso == 200 && info.fNumber > 2.79 && info.fNumber < 2.81 && info.focalLength == 35,
         "the exposure values");
    PASS_EQUAL([info exposureSummary], @"1/125 s, f/2.8, ISO 200, 35 mm", "in a line");
  END_SET("JPEG with EXIF, little-endian")

  START_SET("JPEG with EXIF, big-endian")
    PLImageInfo *info = [PLImageInfo infoWithData: jpeg(exifBlock(YES, 3, "1999:12:31 23:59:59"), 640, 480)];
    PASS(info.pixelWidth == 640 && info.pixelHeight == 480 && info.orientation == 3,
         "the other byte order reads the same");
    PASS_EQUAL(info.dateTaken, localDate(1999, 12, 31, 23, 59, 59), "with its date");
    PASS([info uprightWidth] == 640, "upside down keeps its width");
  END_SET("JPEG with EXIF, big-endian")

  START_SET("JPEG without EXIF")
    PLImageInfo *info = [PLImageInfo infoWithData: jpeg(nil, 320, 200)];
    PASS(info.pixelWidth == 320 && info.pixelHeight == 200, "the size");
    PASS(info.orientation == 1 && info.dateTaken == nil && info.cameraMake == nil,
         "upright, and nothing else known");
    PASS([info exposureSummary] == nil, "no exposure line");
  END_SET("JPEG without EXIF")

  START_SET("unset camera clock")
    PLImageInfo *info = [PLImageInfo infoWithData: jpeg(exifBlock(NO, 1, "0000:00:00 00:00:00"), 10, 10)];
    PASS(info.dateTaken == nil, "a date of zeros is no date");
    PASS(PLDateFromEXIFString(@"2024:13:01 00:00:00") == nil, "nor is a thirteenth month");
    PASS(PLDateFromEXIFString(@"garbage") == nil, "nor text");
  END_SET("unset camera clock")

  START_SET("damaged")
    NSMutableData *exif = [[exifBlock(NO, 6, "2024:06:01 14:30:05") mutableCopy] autorelease];
    /* An IFD pointing past the end, and one with a huge entry count */
    ((uint8_t *)[exif mutableBytes])[4] = 0xF0;
    PLImageInfo *info = [PLImageInfo infoWithData: jpeg(exif, 100, 50)];
    PASS(info.pixelWidth == 100 && info.orientation == 1, "a broken EXIF block is skipped");
    NSData *cut = [jpeg(exifBlock(NO, 6, "2024:06:01 14:30:05"), 100, 50) subdataWithRange: NSMakeRange(0, 60)];
    info = [PLImageInfo infoWithData: cut];
    PASS_EQUAL(info.format, @"JPEG", "a file cut short is still a JPEG");
    info = [PLImageInfo infoWithData: [NSData dataWithBytes: "\xFF\xD8\xFF" length: 3]];
    PASS(info.pixelWidth == 0, "with nothing in it, no size");
    info = [PLImageInfo infoWithData: [NSData dataWithBytes: "hello world" length: 11]];
    PASS(info.format == nil, "text is no picture");
  END_SET("damaged")

  START_SET("PNG and GIF")
    NSMutableData *png = [NSMutableData dataWithBytes: "\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR" length: 16];
    uint8_t dims[8] = { 0, 0, 0x05, 0x00, 0, 0, 0x02, 0xD0 };
    [png appendBytes: dims length: 8];
    PLImageInfo *info = [PLImageInfo infoWithData: png];
    PASS([info.format isEqual: @"PNG"] && info.pixelWidth == 1280 && info.pixelHeight == 720, "a PNG's size");
    info = [PLImageInfo infoWithData: [NSData dataWithBytes: "GIF89a\x40\x01\xF0\x00" length: 10]];
    PASS([info.format isEqual: @"GIF"] && info.pixelWidth == 320 && info.pixelHeight == 240, "a GIF's size");
  END_SET("PNG and GIF")

  START_SET("TIFF")
    PLImageInfo *info = [PLImageInfo infoWithData: exifBlock(YES, 8, "2020:02:29 08:00:00")];
    PASS([info.format isEqual: @"TIFF"] && info.orientation == 8, "a TIFF file is read the same way");
    PASS_EQUAL(info.dateTaken, localDate(2020, 2, 29, 8, 0, 0), "with its date");
  END_SET("TIFF")

  [arp release];
  return 0;
}
