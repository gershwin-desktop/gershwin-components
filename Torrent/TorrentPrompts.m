/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentPrompts.h"
#import "TorrentItem.h"
#import "TorrentSession.h"
#import "TorrentViews.h"

@implementation TorrentRemote

+ (TorrentRemote *)storedRemote
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults registerDefaults: @{ @"remote-session-host": @"localhost", @"remote-session-port": @9091 }];
  TorrentRemote *remote = [[TorrentRemote alloc] init];
  remote.remote = [defaults boolForKey: @"remote-session-enabled"];
  remote.host = [defaults stringForKey: @"remote-session-host"];
  remote.port = [defaults integerForKey: @"remote-session-port"];
  remote.authentication = [defaults boolForKey: @"remote-session-requires-authentication"];
  remote.username = [defaults stringForKey: @"remote-session-username"] ?: @"";
  remote.password = [defaults stringForKey: @"remote-session-password"] ?: @"";
  return remote;
}

- (void)store
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setBool: _remote forKey: @"remote-session-enabled"];
  [defaults setObject: _host forKey: @"remote-session-host"];
  [defaults setInteger: _port forKey: @"remote-session-port"];
  [defaults setBool: _authentication forKey: @"remote-session-requires-authentication"];
  [defaults setObject: _username forKey: @"remote-session-username"];
  [defaults setObject: _password forKey: @"remote-session-password"];
}

@end

/* Connects the controls of one dialog with each other. */
@interface TorrentRadios : NSObject
{
@public
  NSButton *first;
  NSButton *second;
  NSArray<NSControl *> *secondOnly;
  NSButton *authentication;
  NSArray<NSControl *> *authOnly;
}
@end

@implementation TorrentRadios

- (void)pick: (id)sender
{
  [first setState: sender == first ? NSOnState : NSOffState];
  [second setState: sender == second ? NSOnState : NSOffState];
  [self update: nil];
}

- (void)update: (id)sender
{
  BOOL enabled = [second state] == NSOnState;
  for (NSControl *control in secondOnly)
    {
      [control setEnabled: enabled];
    }
  for (NSControl *control in authOnly)
    {
      [control setEnabled: enabled && [authentication state] == NSOnState];
    }
}

- (void)chooseFolder: (NSButton *)sender
{
  NSTextField *field = (NSTextField *)[[sender superview] viewWithTag: 1];
  NSString *folder = TorrentChooseFolder([field stringValue]);
  if (folder != nil)
    {
      [field setStringValue: folder];
    }
}

@end

@implementation TorrentPrompts

+ (NSString *)askForURLWithDefault: (NSString *)address
{
  NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 440, 56)];
  [content addSubview: TorrentLabel(@"Open URL or magnet link:", NSMakeRect(16, 30, 408, 20))];
  NSTextField *field = TorrentField(NSMakeRect(16, 4, 408, 22));
  [field setStringValue: address];
  [content addSubview: field];
  return TorrentRunDialog(@"Open URL or Magnet Link", content, @"Open")
    ? [[field stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;
}

+ (NSString *)askForLocationWithDefault: (NSString *)directory
                                session: (id<TorrentSession>)session
                               moveData: (BOOL *)move
{
  NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 440, 110)];
  TorrentRadios *radios = [[TorrentRadios alloc] init];
  [content addSubview: TorrentLabel(@"New location:", NSMakeRect(16, 82, 110, 20))];
  NSTextField *field = TorrentField(NSMakeRect(128, 82, 200, 22));
  [field setTag: 1];
  [field setStringValue: directory ?: @""];
  [content addSubview: field];
  if ([session remoteName] == nil)
    {
      [content addSubview: TorrentPushButton(@"Choose...", NSMakeRect(336, 83, 88, 20),
                                             radios, @selector(chooseFolder:))];
    }
  radios->first = TorrentRadioButton(@"Move from the current folder", NSMakeRect(16, 44, 300, 22));
  radios->second = TorrentRadioButton(@"Local data is already there", NSMakeRect(16, 18, 300, 22));
  [radios->first setState: NSOnState];
  for (NSButton *radio in @[radios->first, radios->second])
    {
      [radio setTarget: radios];
      [radio setAction: @selector(pick:)];
      [content addSubview: radio];
    }
  if (!TorrentRunDialog(@"Set Torrent Location", content, @"Set Location"))
    {
      return nil;
    }
  *move = [radios->first state] == NSOnState;
  return [field stringValue];
}

+ (BOOL)confirmRemovalOf: (NSArray<TorrentItem *> *)items deletingData: (BOOL)deleteData
{
  NSUInteger count = items.count;
  NSUInteger incomplete = 0;
  NSUInteger connected = 0;

  for (TorrentItem *item in items)
    {
      incomplete += [item isDone] ? 0 : 1;
      connected += item.peersConnected > 0 ? 1 : 0;
    }
  NSString *question = !deleteData
    ? (count == 1 ? @"Remove torrent?" : [NSString stringWithFormat: @"Remove %lu torrents?", (unsigned long)count])
    : (count == 1 ? @"Delete this torrent's downloaded files?"
                  : [NSString stringWithFormat: @"Delete these %lu torrents' downloaded files?", (unsigned long)count]);

  NSString *detail = @"";
  if (incomplete == 0 && connected == 0)
    {
      detail = count == 1 ? @"Once removed, continuing the transfer will require the torrent file or magnet link."
                          : @"Once removed, continuing the transfers will require the torrent files or magnet links.";
    }
  else if (count == incomplete)
    {
      detail = count == 1 ? @"This torrent has not finished downloading." : @"These torrents have not finished downloading.";
    }
  else if (count == connected)
    {
      detail = count == 1 ? @"This torrent is connected to peers." : @"These torrents are connected to peers.";
    }
  else
    {
      NSMutableArray<NSString *> *lines = [NSMutableArray array];
      if (connected != 0)
        {
          [lines addObject: connected == 1 ? @"One of these torrents is connected to peers."
                                           : @"Some of these torrents are connected to peers."];
        }
      if (incomplete != 0)
        {
          [lines addObject: incomplete == 1 ? @"One of these torrents has not finished downloading."
                                            : @"Some of these torrents have not finished downloading."];
        }
      detail = [lines componentsJoinedByString: @"\n"];
    }
  /* Cancel is the default, as removing is not to be done by pressing Return. */
  return NSRunAlertPanel(question, @"%@", @"Cancel", deleteData ? @"Delete" : @"Remove", nil, detail) == NSAlertAlternateReturn;
}

+ (TorrentRemote *)askForSessionStartingWith: (TorrentRemote *)current
{
  NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 420, 230)];
  TorrentRadios *radios = [[TorrentRadios alloc] init];
  radios->first = TorrentRadioButton(@"Start Local Session", NSMakeRect(16, 200, 300, 22));
  radios->second = TorrentRadioButton(@"Connect to Remote Session", NSMakeRect(16, 174, 300, 22));
  for (NSButton *radio in @[radios->first, radios->second])
    {
      [radio setTarget: radios];
      [radio setAction: @selector(pick:)];
      [content addSubview: radio];
    }
  [radios->first setState: current.remote ? NSOffState : NSOnState];
  [radios->second setState: current.remote ? NSOnState : NSOffState];

  NSTextField *host = TorrentField(NSMakeRect(140, 142, 260, 22));
  NSTextField *port = TorrentField(NSMakeRect(140, 112, 90, 22));
  radios->authentication = TorrentCheckBox(@"Authentication required", NSMakeRect(36, 82, 260, 22));
  NSTextField *username = TorrentField(NSMakeRect(140, 52, 260, 22));
  NSSecureTextField *password = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(140, 22, 260, 22)];
  NSArray *labels = @[@[@"Host:", @142], @[@"Port:", @112], @[@"Username:", @52], @[@"Password:", @22]];
  for (NSArray *label in labels)
    {
      [content addSubview: TorrentLabel(label[0], NSMakeRect(36, [label[1] doubleValue], 100, 20))];
    }
  [host setStringValue: current.host ?: @""];
  [port setIntegerValue: current.port];
  [radios->authentication setState: current.authentication ? NSOnState : NSOffState];
  [radios->authentication setTarget: radios];
  [radios->authentication setAction: @selector(update:)];
  [username setStringValue: current.username];
  [password setStringValue: current.password];
  for (NSView *view in @[host, port, radios->authentication, username, password])
    {
      [content addSubview: view];
    }
  radios->secondOnly = @[host, port, radios->authentication];
  radios->authOnly = @[username, password];
  [radios update: nil];

  if (!TorrentRunDialog(@"Change Session", content, @"Change"))
    {
      return nil;
    }
  TorrentRemote *remote = [[TorrentRemote alloc] init];
  remote.remote = [radios->second state] == NSOnState;
  remote.host = [host stringValue];
  remote.port = [port integerValue];
  remote.authentication = [radios->authentication state] == NSOnState;
  remote.username = [username stringValue];
  remote.password = [password stringValue];
  return remote;
}

@end
