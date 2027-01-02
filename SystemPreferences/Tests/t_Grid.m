/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SPGridView.h"
#import "AppearanceMetrics.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *attributes;
  NSSize size;

  [NSApplication sharedApplication];
  attributes = [NSDictionary dictionaryWithObject: METRICS_FONT_SYSTEM_REGULAR_11
                                           forKey: NSFontAttributeName];
  size = [@"Boot\nEnvironments" sizeWithAttributes: attributes];
  PASS(NSHeight([SPGridView labelRectFlipped: YES]) >= size.height,
       "a name has room for two lines");
  PASS(NSMaxY([SPGridView labelRectFlipped: YES])
       <= [SPGridView itemSize].height, "the two lines stay inside the item");
  PASS(NSMinY([SPGridView labelRectFlipped: NO]) >= 0,
       "also when the button's coordinates run upwards");

  PASS(([SPGridView dropForNames: [NSArray arrayWithObjects:
          @"Dock", @"Sound", nil]] > 0),
       "a row of one-line names moves down, into the unused second line");
  PASS(([SPGridView dropForNames: [NSArray arrayWithObjects:
          @"Dock", @"Boot Environments", nil]] == 0),
       "a row with a two-line name stays at the top");

  [pool release];
  return 0;
}
