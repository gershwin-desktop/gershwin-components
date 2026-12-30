/* t_IconLoader.m - ObjectTesting coverage for the icons of a list: they are
   downloaded from a web server on the loopback address, kept on disk and
   announced on the main thread.  No Internet.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWIconLoader.h"
#import "TestHTTPServer.h"
#include <unistd.h>

/* Runs the run loop until FLAG is set, for ten seconds at most. */
static void waitFor(BOOL *flag)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
  while (!*flag && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_IconLoader-%d", getpid()]];

  NSImage *square = [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease];
  [square lockFocus];
  [[NSColor blackColor] set];
  NSRectFill(NSMakeRect(0, 0, 8, 8));
  [square unlockFocus];
  NSData *tiff = [square TIFFRepresentation];

  TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
    ^NSData *(NSString *path, NSDictionary *headers) {
      if ([path isEqual: @"/icon.tiff"])
        {
          NSString *head = [NSString stringWithFormat: @"HTTP/1.1 200 OK\r\n"
            @"ETag: \"i\"\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
            (unsigned long)[tiff length]];
          NSMutableData *answer = [NSMutableData dataWithData:
            [head dataUsingEncoding: NSASCIIStringEncoding]];
          [answer appendData: tiff];
          return answer;
        }
      return TestHTTPResponse(404, @{}, @"not found here");
    }];
  NSString *url = [[server base] stringByAppendingString: @"/icon.tiff"];

  START_SET("downloaded")
    __block BOOL arrived = NO;
    BWIconLoader *loader = [[[BWIconLoader alloc] initWithCacheDirectory: root] autorelease];
    loader.didLoad = ^{ arrived = [NSThread isMainThread]; };
    PASS([loader iconForURLString: url] == nil, "nothing is there before the download")
    waitFor(&arrived);
    PASS(arrived, "the arrival is announced on the main thread")
    PASS([[loader iconForURLString: url] size].width > 0, "then the icon is there")
  END_SET("downloaded")

  START_SET("from disk")
    BWIconLoader *loader = [[[BWIconLoader alloc] initWithCacheDirectory: root] autorelease];
    PASS([loader iconForURLString: url] != nil, "a kept copy is shown at once")
    PASS([loader iconForURLString: nil] == nil, "an entry without an address has none")
  END_SET("from disk")

  START_SET("not there")
    __block BOOL arrived = NO;
    BWIconLoader *loader = [[[BWIconLoader alloc] initWithCacheDirectory: root] autorelease];
    loader.didLoad = ^{ arrived = YES; };
    NSString *missing = [[server base] stringByAppendingString: @"/missing.png"];
    PASS([loader iconForURLString: missing] == nil, "a missing icon is not there")
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 1];
    [[NSRunLoop currentRunLoop] runUntilDate: until];
    PASS(!arrived && [loader iconForURLString: missing] == nil,
         "and is not announced")
  END_SET("not there")

  [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
