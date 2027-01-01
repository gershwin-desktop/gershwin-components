/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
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
