/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Shows the tray icons of a program as status items of Menu.app, which draws
 * their menus itself: no session bus and no X system tray are involved.  Lives
 * on the Distributed Objects thread of bridge.m. */

#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <unistd.h>
#include "gad.h"

#import "../../../Libraries/StatusBar/SBRemoteProtocols.h"

static const NSTimeInterval kReconnectInterval = 2.0;
static const NSTimeInterval kCallTimeout = 2.0;

static atomic_int gTrayConnected;

static NSArray *Nodes(const GadNode *menu)
{
  NSMutableArray *nodes = [NSMutableArray array];
  for (int i = 0; i < menu->nchildren; i++)
    {
      const GadNode *child = menu->children[i];
      if (child->separator)
        {
          [nodes addObject:@{ @"separator" : @YES }];
          continue;
        }
      NSMutableDictionary *node = [NSMutableDictionary dictionary];
      node[@"title"] = [NSString stringWithUTF8String:child->title ? child->title : ""] ?: @"";
      node[@"enabled"] = @(child->enabled != 0);
      node[@"state"] = @(child->state);
      if (child->has_submenu)
        {
          node[@"submenu"] = Nodes(child);
        }
      [nodes addObject:node];
    }
  return nodes;
}

/* The toolkits write the screen's resolution into the picture, which would
   size the icon in points instead of the pixels asked for. */
static NSData *WithoutResolution(const void *png, size_t length)
{
  const unsigned char *bytes = png;
  const size_t signature = 8, overhead = 12; /* length, type, checksum */
  NSMutableData *out = [NSMutableData dataWithBytes:bytes length:MIN(signature, length)];
  size_t at = signature;
  while (at + overhead <= length)
    {
      size_t data = ((size_t)bytes[at] << 24) | ((size_t)bytes[at + 1] << 16)
                    | ((size_t)bytes[at + 2] << 8) | bytes[at + 3];
      if (data > length - at - overhead)
        {
          break;
        }
      if (memcmp(bytes + at + 4, "pHYs", 4) != 0)
        {
          [out appendBytes:bytes + at length:data + overhead];
        }
      at += data + overhead;
    }
  return out;
}

@interface GADTray : NSObject <SBRemoteClient>
{
  NSConnection *connection;
  id<SBRemoteHostProtocol> host;
  NSArray *items;
  NSString *program;
  NSTimer *timer;
}
@end

@implementation GADTray

- (void)disconnect
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  host = nil;
  connection = nil;
  atomic_store(&gTrayConnected, 0);
}

- (void)connectionDied:(NSNotification *)note
{
  if ([note object] == connection)
    {
      [self disconnect];
    }
}

- (void)connect
{
  const char *override = getenv("GAD_STATUS_SERVER_NAME");
  NSString *name = override ? [NSString stringWithUTF8String:override] : SBRemoteScopedServerName();
  NSConnection *found = [NSConnection connectionWithRegisteredName:name host:nil];
  if (found == nil)
    {
      return;
    }
  [found setRequestTimeout:kCallTimeout];
  [found setReplyTimeout:kCallTimeout];
  id proxy = [found rootProxy];
  if (proxy == nil)
    {
      return;
    }
  [proxy setProtocolForProxy:@protocol(SBRemoteHostProtocol)];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(connectionDied:)
                                               name:NSConnectionDidDieNotification
                                             object:found];
  connection = found;
  host = proxy;
  atomic_store(&gTrayConnected, 1);
}

- (void)deliver
{
  @try
    {
      if (host == nil && [items count] > 0)
        {
          [self connect];
        }
      [host updateItems:items
                 client:[NSString stringWithFormat:@"%d", (int)getpid()]
       bundleIdentifier:program
                  proxy:self];
    }
  @catch (NSException *exception)
    {
      [self disconnect];
    }
}

/* Menu.app may start, or restart, after the icon is there. */
- (void)reconnect
{
  if (host == nil && [items count] > 0)
    {
      [self deliver];
    }
}

- (void)send:(NSArray *)args
{
  items = args[0];
  program = args[1];
  if (timer == nil)
    {
      timer = [NSTimer scheduledTimerWithTimeInterval:kReconnectInterval
                                               target:self
                                             selector:@selector(reconnect)
                                             userInfo:nil
                                              repeats:YES];
    }
  [self deliver];
}

- (oneway void)chooseMenuItemOf:(bycopy NSString *)identifier path:(bycopy NSArray *)path
{
  int count = (int)[path count];
  int indexes[count > 0 ? count : 1];
  for (int i = 0; i < count; i++)
    {
      indexes[i] = [path[i] intValue];
    }
  gad_module_tray_choose([identifier UTF8String], indexes, count);
}

/* Every icon sent has a menu, so a click opens that in Menu.app. */
- (oneway void)clickItem:(bycopy NSString *)identifier count:(NSInteger)count
{
}

/* The menu is sent whenever it changes; nothing is built on opening. */
- (oneway void)menuOf:(bycopy NSString *)identifier opened:(BOOL)opened
{
}

/* Whether an icon shows is the program's choice alone. */
- (oneway void)setVisible:(BOOL)visible ofItem:(bycopy NSString *)identifier
{
}

@end

int gad_tray_connected(void)
{
  return atomic_load(&gTrayConnected);
}

void gad_tray_send(const GadTrayItem *list, int count, const char *program)
{
  static GADTray *tray;
  static dispatch_once_t once;
  @autoreleasepool
    {
      dispatch_once(&once, ^{ tray = [[GADTray alloc] init]; });
      NSMutableArray *items = [NSMutableArray array];
      for (int i = 0; i < count; i++)
        {
          const GadTrayItem *item = &list[i];
          /* A hidden icon is left out: Menu.app keeps its own choice of what
             is visible once it has seen an item. */
          if (!item->visible)
            {
              continue;
            }
          NSMutableDictionary *state = [NSMutableDictionary dictionary];
          NSString *identifier = [NSString stringWithUTF8String:item->id] ?: @"";
          NSString *title = [NSString stringWithUTF8String:item->title ? item->title : ""] ?: @"";
          state[@"id"] = identifier;
          state[@"name"] = identifier;
          /* The picture says it; a title would take room beside it. */
          state[@"title"] = item->png != NULL ? @"" : title;
          state[@"toolTip"] = title;
          state[@"visible"] = @YES;
          state[@"enabled"] = @YES;
          state[@"length"] = @(-1.0); /* NSVariableStatusItemLength */
          if (item->png != NULL)
            {
              state[@"image"] = WithoutResolution(item->png, item->png_length);
            }
          if (item->menu != NULL)
            {
              state[@"menu"] = Nodes(item->menu);
            }
          [items addObject:state];
        }
      [tray performSelector:@selector(send:)
                   onThread:(__bridge NSThread *)gad_bridge_thread()
                 withObject:@[ items, [NSString stringWithUTF8String:program] ?: @"" ]
              waitUntilDone:NO];
    }
}
