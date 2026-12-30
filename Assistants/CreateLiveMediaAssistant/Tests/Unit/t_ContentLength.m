/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The size of an image at an address, asked without fetching it.  A file
 * address stands in for a server, so no network is needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMStreamDownloader.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     @"clm-content-length.img"];
  NSError *error = nil;

  [[NSMutableData dataWithLength: 12345] writeToFile: path atomically: YES];
  PASS([CLMStreamDownloader contentLengthOfURL: [NSURL fileURLWithPath: path]
                                         error: &error] == 12345,
       "the length is read");
  [[NSFileManager defaultManager] removeFileAtPath: path handler: nil];

  PASS([CLMStreamDownloader contentLengthOfURL: [NSURL fileURLWithPath: path]
                                         error: &error] == -1 && error != nil,
       "a missing file is an error");
  error = nil;
  PASS([CLMStreamDownloader contentLengthOfURL:
          [NSURL URLWithString: @"http://127.0.0.1:1/os.iso"]
                                         error: &error] == -1 && error != nil,
       "an unreachable server is an error");

  [arp release];
  return 0;
}
