/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Details arrow of the progress window, opened and closed many times:
   slowly, and again while the window is still growing or shrinking.  After
   every motion the arrow, the box and the window's height agree, the box
   is the real one (no picture of it is left over), and the window's top
   edge has not moved.  Clicking during a motion used to fade in a picture
   of the Stop button, stretched to the box's size, and leave the window a
   pixel higher.  Needs DISPLAY (a private Xvfb). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SWProgressWindowController.h"

static void Spin(NSTimeInterval seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([until timeIntervalSinceNow] > 0) {
    NSEvent *event = [NSApp nextEventMatchingMask:NSAnyEventMask
                                        untilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]
                                           inMode:NSDefaultRunLoopMode
                                          dequeue:YES];
    if (event != nil) {
      [NSApp sendEvent:event];
    }
  }
}

/* The motion takes 0.22 s; this is well past it. */
static void Settle(void)
{
  Spin(0.6);
}

static BOOL Resting(SWProgressWindowController *controller, BOOL open,
                    CGFloat top, CGFloat closedHeight, CGFloat openHeight)
{
  NSWindow *window = [controller window];
  NSButton *arrow = [controller valueForKey:@"_detailsButton"];
  NSScrollView *box = [controller valueForKey:@"_phasesScroll"];
  CGFloat height = NSHeight([[window contentView] frame]);
  return [arrow state] == (open ? NSOnState : NSOffState)
         && [box isHidden] == !open
         && fabs(height - (open ? openHeight : closedHeight)) < 0.01
         && fabs(NSMaxY([window frame]) - top) < 0.01
         && [controller valueForKey:@"_detailsAnimTimer"] == nil;
}

/* How much of the part of the box already inside the window, left of the
   Stop button and away from its border and scroller, is drawn white, as the
   box's list is: from the window's own buffer, so this is what is on the
   screen.  -1 when none of the box is inside the window yet. */
static double WhiteShareOfBox(SWProgressWindowController *controller)
{
  NSView *content = [[controller window] contentView];
  NSScrollView *box = [controller valueForKey:@"_phasesScroll"];
  NSButton *stop = [controller valueForKey:@"_stopButton"];
  NSRect area = NSIntersectionRect(NSInsetRect([box frame], 6, 6), [content bounds]);
  area.size.width = MIN(NSWidth(area), NSMinX([stop frame]) - 6 - NSMinX(area));
  if (NSHeight(area) < 4 || NSWidth(area) < 4) {
    return -1;
  }
  NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect:area];
  [content cacheDisplayInRect:area toBitmapImageRep:rep];
  NSInteger white = 0, all = 0;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y += 2) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x += 2) {
      NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      all++;
      if ([color redComponent] > 0.95 && [color greenComponent] > 0.95 && [color blueComponent] > 0.95) {
        white++;
      }
    }
  }
  return all > 0 ? (double)white / all : -1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  SWProgressWindowController *controller = [[SWProgressWindowController alloc] init];
  SWProgressPhase *phase = [[[SWProgressPhase alloc] init] autorelease];
  [phase setIdentifier:@"repos"];
  [phase setTitle:@"Update the repositories"];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 12; i++) {
    SWProgressItem *item = [[[SWProgressItem alloc] init] autorelease];
    [item setTitle:[NSString stringWithFormat:@"repository %d", i]];
    [items addObject:item];
  }
  [phase setItems:items];
  [controller setPhases:@[ phase ]];
  [controller showWindow:nil];
  NSWindow *window = [controller window];
  /* Near the top of the screen, so the open window fits below its top
     edge: a centered one does not on a small screen at scale 2, and is
     then rightly moved up to stay on it. */
  NSRect screen = [[window screen] visibleFrame];
  [window setFrameTopLeftPoint:NSMakePoint(NSMinX([window frame]), NSMaxY(screen) - 10)];
  Spin(1.0);

  NSButton *arrow = [controller valueForKey:@"_detailsButton"];
  CGFloat top = NSMaxY([window frame]);
  CGFloat closedHeight = NSHeight([[window contentView] frame]);

  START_SET("opening and closing")
    PASS([arrow state] == NSOffState && [[controller valueForKey:@"_phasesScroll"] isHidden],
         "Details starts closed");
    [arrow performClick:nil];
    Settle();
    CGFloat openHeight = NSHeight([[window contentView] frame]);
    PASS(openHeight > closedHeight + 100, "opening grows the window by the box");
    PASS(Resting(controller, YES, top, closedHeight, openHeight),
         "open: arrow down, box shown, top edge where it was");
    [arrow performClick:nil];
    Settle();
    PASS(Resting(controller, NO, top, closedHeight, openHeight),
         "closed: arrow right, box hidden, top edge where it was");

    BOOL allRight = YES;
    for (int i = 0; i < 10; i++) {
      [arrow performClick:nil];
      Settle();
      allRight = allRight && Resting(controller, i % 2 == 0, top, closedHeight, openHeight);
    }
    PASS(allRight, "opened and closed five times, each time as the first");

    /* Clicks while the window is still moving, closed at the start. */
    for (int i = 0; i < 7; i++) {
      [arrow performClick:nil];
      Spin(0.08);
    }
    Settle();
    PASS(Resting(controller, YES, top, closedHeight, openHeight),
         "clicked seven times during the motion: open, at rest, nothing moved");
    for (int i = 0; i < 6; i++) {
      [arrow performClick:nil];
      Spin(0.05);
    }
    Settle();
    PASS(Resting(controller, YES, top, closedHeight, openHeight),
         "six more: open again, and the top edge has not crept");

    /* Two clicks before the motion takes a single step. */
    [arrow performClick:nil];
    [arrow performClick:nil];
    Settle();
    PASS(Resting(controller, YES, top, closedHeight, openHeight),
         "a click undone at once leaves the window as it was");
    [arrow performClick:nil];
    Settle();
    PASS(Resting(controller, NO, top, closedHeight, openHeight), "and it still closes");
  END_SET("opening and closing")

  START_SET("what is drawn while it moves")
    /* Closed now.  Partway through opening, and partway through opening
       again after a click that turned it around: the box rolls in as the
       box.  The fade it once had showed a picture of whatever the window
       held where the box would be, the Stop button, stretched. */
    [arrow performClick:nil];
    Spin(0.1);
    double share = WhiteShareOfBox(controller);
    PASS(share > 0.9, "opening: the box rolls in as its white list (%.2f white)", share);
    [arrow performClick:nil];
    Spin(0.05);
    [arrow performClick:nil];
    Spin(0.06);
    share = WhiteShareOfBox(controller);
    PASS(share > 0.9, "turned around and opening again: still the list (%.2f white)", share);
    Settle();
  END_SET("what is drawn while it moves")

  [controller close];
  [controller release];
  [pool release];
  return 0;
}
