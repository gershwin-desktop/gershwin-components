/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentItem.h"
#import "TorrentRpcSession.h"

/* Answers from a table and records what was asked. */
@interface FakeTransport : NSObject <TorrentTransport>
{
@public
  NSMutableArray<NSDictionary *> *requests;
  NSMutableDictionary<NSString *, NSDictionary *> *replies;
}
@end

@implementation FakeTransport

- (instancetype)init
{
  self = [super init];
  requests = [NSMutableArray array];
  replies = [NSMutableDictionary dictionary];
  return self;
}

- (NSString *)remoteName
{
  return @"box:9091";
}

- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error
{
  [requests addObject: request];
  return replies[request[@"method"]] ?: @{@"result": @"success", @"arguments": @{}};
}

- (void)shutdown
{
}

@end

static NSDictionary *Reply(NSDictionary *arguments)
{
  return @{@"result": @"success", @"arguments": arguments};
}

int main(void)
{
  @autoreleasepool
    {
      FakeTransport *transport = [[FakeTransport alloc] init];
      TorrentRpcSession *session = [[TorrentRpcSession alloc] initWithTransport: transport];
      transport->replies[@"session-get"] = Reply(@{@"seedRatioLimited": @YES, @"seedRatioLimit": @1.5,
                                                   @"peer-port": @51413, @"download-dir": @"/d"});
      transport->replies[@"torrent-get"] = Reply(@{@"torrents": @[@{
        @"id": @7, @"name": @"n", @"status": @4, @"metadataPercentComplete": @1,
        @"rateDownload": @2500, @"seedRatioMode": @0, @"error": @0, @"errorString": @"ignored",
        @"trackerStats": @[@{@"announce": @"http://tr.example.org/a"},
                           @{@"sitename": @"tr", @"announce": @"x"}]
      }]});

      PASS([session integerSettingForKey: @"peer-port"] == 51413, "reads a setting");
      PASS([session doubleSettingForKey: @"ratio-limit"] == 1.5, "renamed setting");
      TorrentItem *item = [session snapshot].firstObject;
      PASS(item.torrentID == 7 && item.downloadRate == 2.5, "list entry with rate in kB/s");
      PASS(item.seedRatioLimit == 1.5, "global ratio applies");
      PASS_EQUAL(item.errorText, @"", "no error code, no error");
      PASS([item.trackerNames containsObject: @"tr.example.org"] && item.trackerNames.count == 2,
           "tracker names, from the host when none is sent");

      [session setDoubleSetting: 2 forKey: @"ratio-limit"];
      NSDictionary *request = transport->requests.lastObject;
      PASS([request[@"method"] isEqual: @"session-set"] && request[@"arguments"][@"seedRatioLimit"] != nil,
           "writes the protocol's name");

      NSUInteger before = transport->requests.count;
      [session stopTorrents: @[]];
      PASS(transport->requests.count == before, "an empty selection does not stop everything");
      [session removeTorrents: @[@1] deleteData: YES];
      request = transport->requests.lastObject;
      PASS_EQUAL(request[@"arguments"], (@{@"ids": @[@1], @"delete-local-data": @YES}), "remove");

      transport->replies[@"torrent-add"] = Reply(@{@"torrent-duplicate": @{}});
      TorrentAddRequest *add = [[TorrentAddRequest alloc] init];
      add.link = @"magnet:?xt=urn:btih:0";
      NSError *error = nil;
      PASS(![session addTorrent: add error: &error] && error != nil, "duplicate is an error");
      transport->replies[@"torrent-add"] = @{@"result": @"invalid or corrupt torrent file"};
      PASS(![session addTorrent: add error: &error]
           && [error.localizedDescription isEqual: @"invalid or corrupt torrent file"],
           "the server's reason is shown");

      transport->replies[@"session-stats"] = Reply(@{@"current-stats": @{@"uploadedBytes": @10}});
      PASS([session sessionStats].ratio == -2, "upload without download is infinite");

      [session setBoolSetting: YES forKey: @"show-options-window"];
      PASS([session boolSettingForKey: @"show-options-window"], "client preference stays local");

      NSDate *now = [NSDate date];
      NSDate *nextWeek = [now dateByAddingTimeInterval: 8 * 86400];
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"blocklist-update-date"];
      [session setBoolSetting: YES forKey: @"blocklist-updates-enabled"];
      transport->replies[@"session-get"] = Reply(@{@"blocklist-enabled": @NO, @"blocklist-size": @0});
      /* Changing a setting makes the session ask again. */
      [session setBoolSetting: NO forKey: @"blocklist-enabled"];
      PASS(![session isBlocklistUpdateDueAt: now], "a disabled blocklist is not fetched");
      transport->replies[@"session-get"] = Reply(@{@"blocklist-enabled": @YES, @"blocklist-size": @0});
      [session setBoolSetting: YES forKey: @"blocklist-enabled"];
      PASS([session isBlocklistUpdateDueAt: now], "a blocklist without rules is fetched");

      transport->replies[@"blocklist-update"] = Reply(@{@"blocklist-size": @12});
      transport->replies[@"session-get"] = Reply(@{@"blocklist-enabled": @YES, @"blocklist-size": @12});
      __block BOOL done = NO;
      [session updateBlocklistWithCompletion: ^(NSInteger rules, NSString *errorText) { done = YES; }];
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5];
      while (!done && [limit timeIntervalSinceNow] > 0)
        {
          [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        }
      PASS(done && ![session isBlocklistUpdateDueAt: now], "a fresh blocklist is left alone");
      PASS([session isBlocklistUpdateDueAt: nextWeek], "a week old blocklist is fetched again");
      [session setBoolSetting: NO forKey: @"blocklist-updates-enabled"];
      PASS(![session isBlocklistUpdateDueAt: nextWeek], "unless automatic updates are off");
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"blocklist-update-date"];
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"blocklist-updates-enabled"];
    }
  return 0;
}
