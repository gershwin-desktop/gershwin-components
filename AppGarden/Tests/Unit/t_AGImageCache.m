/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the image cache makes of files that are on the disk already, so
   nothing is downloaded; headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "../../Services/AGImageCache.h"
#import "AGApp.h"

@interface AGImageCache (Tests)
- (NSString *)diskPathForURL:(NSURL *)url;
@end

/* An application whose icon stands behind one byte that is not part of it. */
@interface WrappedApp : AGApp
@end

@implementation WrappedApp
- (NSURL *)iconURL
{
  return [NSURL URLWithString: @"https://icons.example.org/wrapped"];
}
- (NSData *)pictureInIconData:(NSData *)data
{
  return [data subdataWithRange: NSMakeRange(1, [data length] - 1)];
}
@end

static NSData *png(NSInteger side)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
      pixelsWide: side pixelsHigh: side bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES
      isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0] autorelease];
  memset([rep bitmapData], 200, (size_t)([rep bytesPerRow] * side));
  return [rep representationUsingType: NSPNGFileType properties: @{}];
}

/* The width of the picture, 0 when there is none. */
static NSInteger widthOf(void (^request)(void (^)(NSImage *, NSError *)))
{
  __block NSInteger width = -1;
  request(^(NSImage *image, NSError *error) {
    width = (image != nil && error == nil)
        ? [[[image representations] firstObject] pixelsWide] : 0;
  });
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 20];
  while (width == -1 && [end timeIntervalSinceNow] > 0)
    {
      @autoreleasepool
        {
          [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                   beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
        }
    }
  return width;
}

int main(void)
{
  @autoreleasepool {
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [[NSProcessInfo processInfo] globallyUniqueString]];
  AGImageCache *cache = [[[AGImageCache alloc] initWithCacheDirectory: dir] autorelease];

  START_SET("file names")
    NSString *one = [cache diskPathForURL: [NSURL URLWithString: @"https://a.example.org/app/icon.png"]];
    PASS_EQUAL([one lastPathComponent], @"a.example.org%2Fapp%2Ficon.png", "a name tells the address");
    PASS(![one isEqual: [cache diskPathForURL: [NSURL URLWithString: @"https://b.example.org/app/icon.png"]]],
         "the same path on another host is another file");
    PASS(![one isEqual: [cache diskPathForURL: [NSURL URLWithString: @"https://a.example.org/app/icon.png?v=2"]]],
         "and so is another query");
    NSString *path = [@"" stringByPaddingToLength: 400 withString: @"long" startingAtIndex: 0];
    NSString *first = [cache diskPathForURL: [NSURL URLWithString:
        [NSString stringWithFormat: @"https://a.example.org/%@/1.png", path]]];
    NSString *second = [cache diskPathForURL: [NSURL URLWithString:
        [NSString stringWithFormat: @"https://a.example.org/%@/2.png", path]]];
    PASS([[first lastPathComponent] length] == 200, "a long address is cut");
    PASS(![first isEqual: second], "and still told from one with the same beginning");
  END_SET("file names")

  START_SET("reading")
    NSURL *large = [NSURL URLWithString: @"https://icons.example.org/large.png"];
    [png(600) writeToFile: [cache diskPathForURL: large] atomically: YES];
    PASS(widthOf(^(void (^done)(NSImage *, NSError *)) {
      [cache imageForURL: large completion: done];
    }) == 600, "a screenshot keeps its size");

    NSData *icon = png(600);
    NSMutableData *wrapped = [NSMutableData dataWithBytes: "x" length: 1];
    [wrapped appendData: icon];
    WrappedApp *app = [[[WrappedApp alloc] initWithFeedItem: @{ @"name": @"Wrapped" }] autorelease];
    NSString *path = [cache diskPathForURL: [app iconURL]];
    [wrapped writeToFile: path atomically: YES];
    PASS(widthOf(^(void (^done)(NSImage *, NSError *)) {
      [cache iconForApp: app completion: done];
    }) == (NSInteger)AGImageCacheIconPixelSize, "an icon is read as its application says, and made smaller");
    PASS([[NSData dataWithContentsOfFile: path] isEqual: wrapped], "the file stays as it was downloaded");

    NSURL *refused = [NSURL URLWithString: @"https://icons.example.org/refused.png"];
    path = [cache diskPathForURL: refused];
    [icon writeToFile: path atomically: YES];
    __block int calls = 0;
    void (^request)(void (^)(NSImage *, NSError *)) = ^(void (^done)(NSImage *, NSError *)) {
      [cache imageForURL: refused maximumPixelSize: 0 reader: ^NSData *(NSData *data) {
        (void)data;
        calls++;
        return nil;
      } completion: done];
    };
    PASS(widthOf(request) == 0 && calls == 1, "a refused picture is not shown");
    PASS(![fm fileExistsAtPath: path], "and not kept");
    PASS(widthOf(request) == 0 && calls == 1, "nor asked for again");

    NSString *own = [dir stringByAppendingPathComponent: @"an application.png"];
    [png(48) writeToFile: own atomically: YES];
    PASS(widthOf(^(void (^done)(NSImage *, NSError *)) {
      [cache imageForURL: [NSURL fileURLWithPath: own] completion: done];
    }) == 48, "the icon of an installed application is read where it is");
    own = [dir stringByAppendingPathComponent: @"damaged.png"];
    [@"damaged picture" writeToFile: own atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    PASS(widthOf(^(void (^done)(NSImage *, NSError *)) {
      [cache imageForURL: [NSURL fileURLWithPath: own] completion: done];
    }) == 0 && [fm fileExistsAtPath: own], "and never removed, even when it is no picture");
  END_SET("reading")

  START_SET("leaving the screen")
    /* As many as are read at once, which wait here. */
    NSLock *gate = [[[NSLock alloc] init] autorelease];
    NSData *icon = png(64);
    [gate lock];
    for (int i = 0; i < 4; i++)
      {
        NSURL *url = [NSURL URLWithString: [NSString stringWithFormat: @"https://icons.example.org/busy/%d", i]];
        [icon writeToFile: [cache diskPathForURL: url] atomically: YES];
        [cache imageForURL: url maximumPixelSize: 0 reader: ^NSData *(NSData *data) {
          [gate lock];
          [gate unlock];
          return data;
        } completion: ^(NSImage *image, NSError *error) {
          (void)image;
          (void)error;
        }];
      }
    NSURL *passed = [NSURL URLWithString: @"https://icons.example.org/passed.png"];
    [icon writeToFile: [cache diskPathForURL: passed] atomically: YES];
    __block int calls = 0;
    void (^request)(void (^)(NSImage *, NSError *)) = ^(void (^done)(NSImage *, NSError *)) {
      [cache imageForURL: passed maximumPixelSize: 0 reader: ^NSData *(NSData *data) {
        calls++;
        return data;
      } completion: done];
    };
    __block BOOL isShown = NO;
    request(^(NSImage *image, NSError *error) {
      (void)image;
      (void)error;
      isShown = YES;
    });
    [cache cancelRequestsForURL: passed];
    [gate unlock];
    [[cache valueForKey: @"_queue"] waitUntilAllOperationsAreFinished];
    PASS(calls == 0 && !isShown, "an icon nobody looks at any more is not fetched");
    PASS(widthOf(request) == 64 && calls == 1, "until somebody does again");
  END_SET("leaving the screen")

  [fm removeItemAtPath: dir error: NULL];
  }
  return 0;
}
