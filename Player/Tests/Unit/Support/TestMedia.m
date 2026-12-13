/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TestMedia.h"
#include <unistd.h>
#include <string.h>
#include <netinet/in.h>
#include <sys/socket.h>

static void put32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff };
  [d appendBytes: b length: 4];
}

static void put16(NSMutableData *d, uint16_t v)
{
  uint8_t b[2] = { v & 0xff, (v >> 8) & 0xff };
  [d appendBytes: b length: 2];
}

NSString *TestMediaWriteTaggedWAV(NSString *tag, NSTimeInterval seconds,
                                  NSDictionary *info)
{
  const uint32_t rate = 8000;
  uint32_t dataBytes = (uint32_t)(seconds * rate) * 2;
  NSMutableData *list = [NSMutableData data];

  if ([info count] > 0)
    {
      NSMutableData *items = [NSMutableData data];
      NSEnumerator *e = [info keyEnumerator];
      NSString *key;
      while ((key = [e nextObject]) != nil)
        {
          NSData *value = [[info objectForKey: key] dataUsingEncoding: NSUTF8StringEncoding];
          uint32_t size = (uint32_t)[value length] + 1;   /* NUL terminated */
          [items appendBytes: [key UTF8String] length: 4];
          put32(items, size);
          [items appendData: value];
          [items increaseLengthBy: 1 + (size & 1)];       /* pad to even */
        }
      [list appendBytes: "LIST" length: 4];
      put32(list, 4 + (uint32_t)[items length]);
      [list appendBytes: "INFO" length: 4];
      [list appendData: items];
    }

  NSMutableData *d = [NSMutableData data];
  /* RIFF header, little endian as the format demands */
  [d appendBytes: "RIFF" length: 4];
  put32(d, 36 + (uint32_t)[list length] + 8 + dataBytes);
  [d appendBytes: "WAVEfmt " length: 8];
  put32(d, 16);
  put16(d, 1);            /* PCM */
  put16(d, 1);            /* mono */
  put32(d, rate);
  put32(d, rate * 2);
  put16(d, 2);
  put16(d, 16);
  [d appendData: list];
  [d appendBytes: "data" length: 4];
  put32(d, dataBytes);
  [d increaseLengthBy: dataBytes];

  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"player-%@-%d.wav", tag, (int)getpid()]];
  [d writeToFile: path atomically: YES];
  return path;
}

NSString *TestMediaWriteSilentWAV(NSString *tag, NSTimeInterval seconds)
{
  return TestMediaWriteTaggedWAV(tag, seconds, nil);
}

NSString *TestMediaWriteY4M(NSString *tag, int width, int height,
                            int frames, int rate)
{
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"%@-%d-%@.y4m", tag, (int)getpid(),
      [[NSProcessInfo processInfo] globallyUniqueString]]];
  NSMutableData *data = [NSMutableData data];
  NSString *header = [NSString stringWithFormat:
    @"YUV4MPEG2 W%d H%d F%d:1 Ip A1:1 C420jpeg\n", width, height, rate];
  NSUInteger lumaSize = (NSUInteger)width * height;
  NSUInteger chromaSize = (NSUInteger)((width + 1) / 2) * ((height + 1) / 2);
  NSMutableData *picture = [NSMutableData dataWithLength: lumaSize + 2 * chromaSize];
  memset([picture mutableBytes], 128, [picture length]);
  int i;

  [data appendData: [header dataUsingEncoding: NSASCIIStringEncoding]];
  for (i = 0; i < frames; i++)
    {
      [data appendBytes: "FRAME\n" length: 6];
      [data appendData: picture];
    }
  return [data writeToFile: path atomically: NO] ? path : nil;
}

NSString *TestMediaSilentServerURL(void)
{
  static NSString *url;
  if (url == nil)
    {
      struct sockaddr_in addr;
      socklen_t len = sizeof(addr);
      memset(&addr, 0, sizeof(addr));
      addr.sin_family = AF_INET;
      addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
      int listener = socket(AF_INET, SOCK_STREAM, 0);
      /* Never accepted: the kernel completes the connection, the request
       * goes out, and no answer ever comes */
      if (listener < 0
          || bind(listener, (struct sockaddr *)&addr, sizeof(addr)) < 0
          || listen(listener, 16) < 0
          || getsockname(listener, (struct sockaddr *)&addr, &len) < 0)
        {
          return @"http://127.0.0.1:9/stream";
        }
      url = [[NSString alloc] initWithFormat: @"http://127.0.0.1:%d/stream",
        (int)ntohs(addr.sin_port)];
    }
  return url;
}

BOOL TestMediaWaitFor(NSTimeInterval timeout, BOOL (^condition)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
  while (!condition())
    {
      if ([end timeIntervalSinceNow] <= 0)
        {
          return NO;
        }
      [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  return YES;
}
