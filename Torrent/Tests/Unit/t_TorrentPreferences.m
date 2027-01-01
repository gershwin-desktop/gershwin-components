/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TorrentPreferencesController.h"
#import "TorrentRpcSession.h"

@interface FakeTransport : NSObject <TorrentTransport>
{
@public
  NSMutableArray<NSDictionary *> *requests;
}
@end

@implementation FakeTransport

- (instancetype)init
{
  self = [super init];
  requests = [[NSMutableArray alloc] init];
  return self;
}

- (NSString *)remoteName
{
  return nil;
}

- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error
{
  [requests addObject: request];
  NSDictionary *arguments = @{};
  if ([request[@"method"] isEqual: @"session-get"])
    {
      arguments = @{@"peer-port": @51413, @"rpc-password": @"{0123456789abcdef"};
    }
  return @{@"result": @"success", @"arguments": arguments};
}

- (void)shutdown
{
}

@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* A failed assertion must end the tool, not wait in an alert panel. */
      NSSetUncaughtExceptionHandler(NULL);
      FakeTransport *transport = [[FakeTransport alloc] init];
      TorrentRpcSession *session = [[TorrentRpcSession alloc] initWithTransport: transport];
      TorrentPreferencesController *preferences =
        [[TorrentPreferencesController alloc] initWithSession: session];

      NSTextField *port = (NSTextField *)[preferences controlForKey: @"peer-port"];
      PASS_EQUAL([port stringValue], @"51413", "a port has no thousands separator");

      NSTextField *password = (NSTextField *)[preferences controlForKey: @"rpc-password"];
      PASS([password isKindOfClass: [NSSecureTextField class]], "a password is not readable");
      PASS_EQUAL([password stringValue], @"", "the stored hash is not shown");

      [transport->requests removeAllObjects];
      [preferences performSelector: @selector(controlChanged:) withObject: password];
      BOOL written = NO;
      for (NSDictionary *request in transport->requests)
        {
          written = written || [request[@"method"] isEqual: @"session-set"];
        }
      PASS(!written, "leaving it empty keeps the password");
    }
  return 0;
}
