/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SPExtent.h"

static NSView *
add(NSView *parent, NSView *child, CGFloat y, CGFloat height)
{
  [child setFrame: NSMakeRect(10, y, 100, height)];
  [parent addSubview: child];
  return child;
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSView *pane;
  NSView *wrapper;
  NSRect used;

  /* Controls need the shared application for their fonts. */
  [NSApplication sharedApplication];
  pane = [[[NSView alloc]
    initWithFrame: NSMakeRect(0, 0, 640, 440)] autorelease];

  used = SPUsedRect(pane);
  PASS(NSEqualRects(used, [pane bounds]),
    "a pane drawing itself is taken whole");

  wrapper = add(pane, [[[NSView alloc] init] autorelease], 0, 440);
  add(wrapper, [[[NSBox alloc] init] autorelease], 200, 100);
  add(wrapper, [[[NSButton alloc] init] autorelease], 320, 30);
  used = SPUsedRect(pane);
  PASS(NSEqualRects(used, NSMakeRect(20, 200, 100, 150)),
    "plain wrapper views do not count, what is in them does");

  [[[wrapper subviews] lastObject] setHidden: YES];
  used = SPUsedRect(pane);
  PASS(NSHeight(used) == 150, "hidden views keep their room, they may show later");

  add(pane, [[[NSButton alloc] init] autorelease], -50, 20);
  used = SPUsedRect(pane);
  PASS(NSMinY(used) == 200, "views wholly outside the pane are ignored");

  {
    NSTextField *status = [[[NSTextField alloc] init] autorelease];

    [status setEditable: NO];
    [status setBezeled: NO];
    [status setDrawsBackground: NO];
    [status setStringValue: @""];
    add(pane, status, 20, 16);
    used = SPUsedRect(pane);
    PASS(NSMinY(used) == 200, "a label with nothing in it takes no room");
  }

  [pool release];
  return 0;
}
