/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentAppDelegate.h"
#import "TorrentEngine.h"
#import "TorrentHttpTransport.h"
#import "TorrentMainMenu.h"
#import "TorrentPrompts.h"
#import "TorrentRpcSession.h"
#import "TorrentWindowController.h"

@implementation TorrentAppDelegate
{
  TorrentRpcSession *_local;
  TorrentRpcSession *_remote;
  TorrentWindowController *_windowController;
  NSMutableArray<NSString *> *_pending;
}

- (NSString *)applicationSupportDirectory
{
  NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
  NSString *directory = [base stringByAppendingPathComponent: @"Torrent"];
  NSError *error = nil;

  if (![[NSFileManager defaultManager] createDirectoryAtPath: directory
                                 withIntermediateDirectories: YES
                                                  attributes: nil
                                                       error: &error])
    {
      NSLog(@"Torrent: cannot create %@: %@", directory, error);
      return nil;
    }
  return directory;
}

- (void)updateBlocklistIfDue: (NSTimer *)timer
{
  if (![_local isBlocklistUpdateDueAt: [NSDate date]])
    {
      return;
    }
  [_local updateBlocklistWithCompletion: ^(NSInteger rules, NSString *errorText) {
    if (errorText != nil)
      {
        NSLog(@"Torrent: blocklist update failed: %@", errorText);
        return;
      }
    NSLog(@"Torrent: blocklist has %ld rules", (long)rules);
  }];
}

- (void)applicationDidFinishLaunching: (NSNotification *)notification
{
  NSString *configDirectory = [self applicationSupportDirectory];
  NSString *downloadDirectory = NSSearchPathForDirectoriesInDomains(NSDownloadsDirectory, NSUserDomainMask, YES).firstObject;

  if (configDirectory == nil)
    {
      [NSApp terminate: nil];
      return;
    }

  TorrentEngine *engine = [[TorrentEngine alloc] initWithConfigDirectory: configDirectory
                                                       downloadDirectory: downloadDirectory];
  if (engine == nil)
    {
      NSLog(@"Torrent: libtransmission session could not start in %@", configDirectory);
      [NSApp terminate: nil];
      return;
    }
  _local = [[TorrentRpcSession alloc] initWithTransport: engine];

  id<TorrentSession> session = _local;
  TorrentRemote *remote = [TorrentRemote storedRemote];
  if (remote.remote)
    {
      _remote = [self sessionForRemote: remote];
      session = _remote != nil ? _remote : _local;
    }

  _windowController = [[TorrentWindowController alloc] initWithSession: session];
  [_windowController setContextMenu: [TorrentMainMenu torrentMenuWithTarget: _windowController]];
  [NSApp setMainMenu: [TorrentMainMenu mainMenuWithTarget: _windowController]];
  if (![session boolSettingForKey: @"start-minimized"])
    {
      [_windowController showWindow: self];
    }
  else if (![session boolSettingForKey: @"show-notification-area-icon"])
    {
      /* Without the icon a window never shown could not be brought back. */
      [_windowController showWindow: self];
      [[_windowController window] miniaturize: self];
    }
  /* A daemon keeps its own list up to date; only ours is our business. */
  [self updateBlocklistIfDue: nil];
  [NSTimer scheduledTimerWithTimeInterval: 60 * 60
                                   target: self
                                 selector: @selector(updateBlocklistIfDue:)
                                 userInfo: nil
                                  repeats: YES];
  /* After launching, so that the options window is not behind the main one. */
  [_windowController performSelector: @selector(addSources:) withObject: _pending afterDelay: 0.5];
  _pending = nil;
}

- (TorrentRpcSession *)sessionForRemote: (TorrentRemote *)remote
{
  TorrentHttpTransport *transport =
    [[TorrentHttpTransport alloc] initWithHost: remote.host
                                          port: remote.port
                                      username: remote.authentication ? remote.username : @""
                                      password: remote.password];
  return transport != nil ? [[TorrentRpcSession alloc] initWithTransport: transport] : nil;
}

- (void)changeSessionFrom: (id)sender
{
  TorrentRemote *remote = [TorrentPrompts askForSessionStartingWith: [TorrentRemote storedRemote]];
  if (remote == nil)
    {
      return;
    }
  [remote store];
  _remote = remote.remote ? [self sessionForRemote: remote] : nil;
  [sender useSession: _remote != nil ? _remote : _local];
}

/* Files opened from the desktop, also while the program starts. */
- (BOOL)application: (NSApplication *)application openFile: (NSString *)filename
{
  if (_windowController != nil)
    {
      [_windowController addSources: @[filename]];
    }
  else
    {
      if (_pending == nil)
        {
          _pending = [NSMutableArray array];
        }
      [_pending addObject: filename];
    }
  return YES;
}

- (void)application: (NSApplication *)application openFiles: (NSArray *)filenames
{
  for (NSString *filename in filenames)
    {
      [self application: application openFile: filename];
    }
}

- (void)applicationWillTerminate: (NSNotification *)notification
{
  [_local shutdown];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)sender
{
  return YES;
}

@end
