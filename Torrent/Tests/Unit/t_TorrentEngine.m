/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentEngine.h"

static NSString *const kList = @"https://github.com/colindean/transmission-blocklist/releases/latest/download/blocklist.gz";

/* The blocklist settings of an engine started on the given saved settings. */
static NSDictionary *Blocklist(NSString *saved)
{
  NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath: directory
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [saved writeToFile: [directory stringByAppendingPathComponent: @"settings.json"]
          atomically: YES
            encoding: NSUTF8StringEncoding
               error: NULL];
  TorrentEngine *engine = [[TorrentEngine alloc] initWithConfigDirectory: directory
                                                       downloadDirectory: directory];
  NSDictionary *reply = [engine responseToRequest: @{@"method": @"session-get"} error: NULL];
  [engine shutdown];
  [engine release];
  [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
  return reply[@"arguments"];
}

int main(void)
{
  @autoreleasepool
    {
      /* Nothing but the program under test should reach the network. */
      NSString *quiet = @"\"dht-enabled\":false,\"lpd-enabled\":false,\"port-forwarding-enabled\":false";

      NSDictionary *first = Blocklist([NSString stringWithFormat: @"{%@}", quiet]);
      PASS_EQUAL(first[@"blocklist-url"], kList, "the default list");
      PASS([first[@"blocklist-enabled"] boolValue], "is in use from the start");

      NSDictionary *chosen = Blocklist([NSString stringWithFormat:
        @"{%@,\"blocklist-url\":\"http://127.0.0.1/mine\",\"blocklist-enabled\":false}", quiet]);
      PASS_EQUAL(chosen[@"blocklist-url"], @"http://127.0.0.1/mine", "a chosen list is kept");
      PASS(![chosen[@"blocklist-enabled"] boolValue], "and so is turning it off");
    }
  return 0;
}
