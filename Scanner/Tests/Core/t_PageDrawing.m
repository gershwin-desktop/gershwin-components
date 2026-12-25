/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SCImage.h"
#import "SCPageListView.h"

/* Gray at the given point of the view (in its own, flipped coordinates) */
static CGFloat grayAt(NSView *view, CGFloat x, CGFloat y)
{
  NSBitmapImageRep *rep;

  [view lockFocus];
  [view drawRect: [view bounds]];
  rep = [[[NSBitmapImageRep alloc]
           initWithFocusedViewRect: NSMakeRect(x, y, 1, 1)] autorelease];
  [view unlockFocus];
  return [[[rep colorAtX: 0 y: 0]
            colorUsingColorSpaceName: NSCalibratedRGBColorSpace] greenComponent];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableData *pixels = [NSMutableData dataWithLength: 100 * 100];
  SCImage *page;
  NSWindow *window;
  NSView *column;
  SCPageListView *list;

  [NSApplication sharedApplication];
  /* A page that is black at the top and white below */
  memset((char *)[pixels mutableBytes] + 50 * 100, 255, 50 * 100);
  page = [[SCImage alloc] initWithWidth: 100 height: 100 samplesPerPixel: 1
                          bitsPerSample: 8 pixels: pixels resolution: 100];
  window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 600)
                                       styleMask: NSBorderlessWindowMask
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
  list = [[SCPageListView alloc] initWithFrame: NSMakeRect(0, 0, 116, 600)];
  /* The list sizes its thumbnails to the view around it */
  column = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 116, 600)];
  [[window contentView] addSubview: column];
  [column addSubview: list];
  [list setShowsBed: NO];
  [list setPages: [NSArray arrayWithObject: page]];
  [window orderFront: nil];

  /* The thumbnail is 100 points square, 8 points from the list's corner */
  PASS(grayAt(list, 58, 20) < 0.2, "the page list shows the top of a page on top");
  PASS(grayAt(list, 58, 95) > 0.8, "and its bottom below");

  [pool release];
  return 0;
}
