/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu bar's background is translucent, so a repaint of one view in the
   bar that does not start from the background lays the gradient over what
   is already there and leaves a brighter strip.  Whatever asks for a
   repaint, the background repaints its whole width first.  Needs a display:
   run under xvfb-run. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "CustomMenuPanel.h"
#import "GSTestPlainTheme.h"

/* Records the rectangles the background paints. */
@interface RecordingBackground : MenuGradientView
{
@public
  NSMutableArray *painted;
}
@end

@implementation RecordingBackground
- (void)drawRect:(NSRect)rect
{
  [painted addObject:[NSValue valueWithRect:rect]];
  [super drawRect:rect];
}
@end

/* Stands in for a menu view or a menu extra: a translucent view in the bar. */
@interface BarItemView : NSView
{
@public
  NSUInteger paints;
}
@end

@implementation BarItemView
- (BOOL)isOpaque
{
  return NO;
}
- (void)drawRect:(NSRect)rect
{
  paints++;
}
@end

static BOOL PaintedWhole(RecordingBackground *background)
{
  NSRect bounds = [background bounds];
  NSEnumerator *e = [background->painted objectEnumerator];
  NSValue *value;
  while ((value = [e nextObject]) != nil) {
    if (NSContainsRect([value rectValue], bounds))
      return YES;
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [[NSAutoreleasePool alloc] init];

  START_SET("MenuBarBackground")
  if (getenv("DISPLAY") == NULL)
    SKIP("no DISPLAY: the bar is a real window, run under xvfb-run")
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 600, 800, 22)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setBackgroundColor:[NSColor clearColor]];
  [window setOpaque:NO];
  RecordingBackground *background = [[RecordingBackground alloc] initWithFrame:NSMakeRect(0, 0, 800, 22)];
  background->painted = [NSMutableArray array];
  [window setContentView:background];
  NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 800, 22)];
  [background addSubview:bar];
  BarItemView *item = [[BarItemView alloc] initWithFrame:NSMakeRect(300, 0, 200, 22)];
  [bar addSubview:item];
  [window orderFront:nil];
  [window display];

  PASS([background isOpaque],
       "the background is where any repaint in the bar starts");

  [background->painted removeAllObjects];
  item->paints = 0;
  [item setNeedsDisplayInRect:NSMakeRect(50, 0, 40, 22)];
  [window displayIfNeeded];
  PASS(item->paints > 0, "the view that asked is repainted");
  PASS(PaintedWhole(background),
       "a part of one view asking repaints the whole background under it first");

  [background->painted removeAllObjects];
  [item display];
  PASS(PaintedWhole(background),
       "a view displaying itself directly repaints the whole background too");

  [background->painted removeAllObjects];
  [bar setNeedsDisplay:YES];
  [window displayIfNeeded];
  PASS(PaintedWhole(background), "so does a view in between");

  [background->painted removeAllObjects];
  [window displayIfNeeded];
  PASS([background->painted count] == 0, "nothing asking repaints nothing");

  [window close];
  END_SET("MenuBarBackground")

  [arp release];
  return 0;
}
