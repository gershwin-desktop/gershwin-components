/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "TorrentAppDelegate.h"

int main(int argc, const char *argv[])
{
  @autoreleasepool
    {
      NSApplication *application = [NSApplication sharedApplication];
      TorrentAppDelegate *delegate = [[TorrentAppDelegate alloc] init];
      [application setDelegate: delegate];
      return NSApplicationMain(argc, argv);
    }
}
