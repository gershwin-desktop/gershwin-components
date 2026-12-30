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

/* The top of the box, its first rows, left of the Stop button and away
   from its border and scroller, as the window's own buffer holds it: what
   is on the screen, in whatever colors the theme draws the list.  One
   brightness per pixel.  nil while that part is not all inside the window
   yet. */
static NSData *TopOfBox(SWProgressWindowController *controller)
{
  NSView *content = [[controller window] contentView];
  NSScrollView *box = [controller valueForKey:@"_phasesScroll"];
  NSButton *stop = [controller valueForKey:@"_stopButton"];
  NSRect frame = [box frame];
  NSRect area = NSMakeRect(NSMinX(frame) + 6, NSMaxY(frame) - 46,
                           NSMinX([stop frame]) - 12 - NSMinX(frame), 40);
  if (!NSContainsRect([content bounds], area) || NSIntersectsRect(area, [stop frame])) {
    return nil;
  }
  NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect:area];
  [content cacheDisplayInRect:area toBitmapImageRep:rep];
  NSMutableData *pixels = [NSMutableData data];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
      NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      float brightness = ([color redComponent] + [color greenComponent] + [color blueComponent]) / 3;
      [pixels appendBytes:&brightness length:sizeof brightness];
    }
  }
  return pixels;
}

/* How far apart two such pictures are on average, per pixel; 1 when they
   cannot be compared. */
static double Apart(NSData *a, NSData *b)
{
  if (a == nil || b == nil || [a length] != [b length] || [a length] == 0) {
    return 1;
  }
  const float *pa = [a bytes];
  const float *pb = [b bytes];
  NSUInteger count = [a length] / sizeof(float);
  double sum = 0;
  for (NSUInteger i = 0; i < count; i++) {
    sum += fabs(pa[i] - pb[i]);
  }
  return sum / count;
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
    /* Closed now.  The top of the box as it looks open and at rest, then
       partway through opening, and partway through opening again after a
       click that turned it around: the box rolls in as the box.  The fade
       it once had showed a picture of whatever the window held where the
       box would be, the Stop button, stretched. */
    [arrow performClick:nil];
    Settle();
    NSData *atRest = TopOfBox(controller);
    PASS(atRest != nil, "the top of the open box is read");
    [arrow performClick:nil];
    Settle();

    [arrow performClick:nil];
    Spin(0.1);
    NSData *moving = TopOfBox(controller);
    PASS(Apart(moving, atRest) < 0.005,
         "opening: the box rolls in as itself (%.4f apart)", Apart(moving, atRest));
    [arrow performClick:nil];
    Spin(0.05);
    [arrow performClick:nil];
    Spin(0.06);
    moving = TopOfBox(controller);
    PASS(Apart(moving, atRest) < 0.005,
         "turned around and opening again: still itself (%.4f apart)", Apart(moving, atRest));
    Settle();
  END_SET("what is drawn while it moves")

  [controller close];
  [controller release];
  [pool release];
  return 0;
}
