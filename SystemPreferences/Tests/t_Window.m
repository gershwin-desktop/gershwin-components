/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SPWindow.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  SPWindow *window;
  NSRect screen;
  NSString *saved;

  [NSApplication sharedApplication];
  screen = [[NSScreen mainScreen] visibleFrame];
  window = [[SPWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 400, 100)
              styleMask: NSTitledWindowMask | NSClosableWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  /* Saved while a pane 400 high was shown. */
  saved = [NSString stringWithFormat: @"100 200 400 400 %d %d %d %d",
    (int)NSMinX(screen), (int)NSMinY(screen),
    (int)NSWidth(screen), (int)NSHeight(screen)];
  [window setFrameFromString: saved];
  PASS(NSMinX([window frame]) == 100, "the window returns to its left edge");
  PASS(NSMaxY([window frame]) == 600,
       "and to its top, although it is lower now (%g)",
       NSMaxY([window frame]));

  [pool release];
  return 0;
}
