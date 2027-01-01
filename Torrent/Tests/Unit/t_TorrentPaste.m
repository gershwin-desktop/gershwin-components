/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TorrentWindowController.h"
#import "TorrentRpcSession.h"

@interface FakeTransport : NSObject <TorrentTransport>
{
@public
  NSMutableArray<NSString *> *added;
}
@end

@implementation FakeTransport

- (instancetype)init
{
  self = [super init];
  added = [[NSMutableArray alloc] init];
  return self;
}

- (NSString *)remoteName
{
  return nil;
}

- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error
{
  NSDictionary *arguments = @{};
  if ([request[@"method"] isEqual: @"session-get"])
    {
      arguments = @{@"download-dir": @"/nonexistent"};
    }
  if ([request[@"method"] isEqual: @"torrent-add"])
    {
      [added addObject: request[@"arguments"][@"filename"]];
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
      NSSetUncaughtExceptionHandler(NULL);
      /* Add without the options window, and without writing to any defaults. */
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      [defaults removeVolatileDomainForName: NSArgumentDomain];
      [defaults setVolatileDomain: [NSDictionary dictionaryWithObject: @"NO" forKey: @"show-options-window"]
                          forName: NSArgumentDomain];
      FakeTransport *transport = [[FakeTransport alloc] init];
      TorrentRpcSession *session = [[TorrentRpcSession alloc] initWithTransport: transport];
      TorrentWindowController *controller = [[TorrentWindowController alloc] initWithSession: session];

      /* Where the menu's Paste ends up when no text field has the keyboard. */
      id delegate = [[controller window] delegate];
      PASS(delegate == controller && [delegate respondsToSelector: @selector(paste:)],
           "the main window takes Paste");

      /* A pasteboard of our own leaves the user's clipboard alone. */
      NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
      NSString *link = @"magnet:?xt=urn:btih:0123456789012345678901234567890123456789";
      [pasteboard declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
      [pasteboard setString: link forType: NSStringPboardType];
      [controller addSourcesFromPasteboard: pasteboard];
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
      PASS([transport->added containsObject: link], "a pasted magnet link is added");
      [pasteboard releaseGlobally];
    }
  return 0;
}
