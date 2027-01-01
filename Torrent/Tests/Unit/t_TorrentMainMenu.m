/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TorrentMainMenu.h"

static NSMenuItem *Item(NSMenu *menu, NSString *top, NSString *title)
{
  return (NSMenuItem *)[[[menu itemWithTitle: top] submenu] itemWithTitle: title];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSObject *target = [[NSObject alloc] init];
      NSMenu *menu = [TorrentMainMenu mainMenuWithTarget: target];

      /* The menu bar reads this as the name of the program. */
      PASS_EQUAL([menu title], @"Torrent", "the main menu is named after the program");
      PASS_EQUAL([[menu itemAtIndex: 0] title], @"Torrent", "the application menu comes first");
      PASS(Item(menu, @"Torrent", @"About Torrent") != nil, "About is in the application menu");
      PASS_EQUAL([Item(menu, @"Torrent", @"Preferences...") keyEquivalent], @",", "Preferences has Command-comma");
      PASS_EQUAL([Item(menu, @"Torrent", @"Quit Torrent") keyEquivalent], @"q", "Quit is in the application menu");
      PASS([Item(menu, @"Torrent", @"Hide Torrent") target] == nil, "Hide goes to the application");
      PASS_EQUAL([Item(menu, @"File", @"Close Window") keyEquivalent], @"w", "windows close from the File menu");
      PASS([Item(menu, @"File", @"Close Window") target] == nil, "closing goes to the key window");
      PASS(Item(menu, @"Transfers", @"Pause") != nil, "torrent actions are under Transfers");
      PASS(Item(menu, @"Window", @"Minimize") != nil, "there is a Window menu");
    }
  return 0;
}
