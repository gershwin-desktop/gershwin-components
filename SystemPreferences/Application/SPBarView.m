/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPBarView.h"
#import "AppearanceMetrics.h"

static const CGFloat kSegmentWidth = 30.0;

/* A small filled triangle pointing left or right. */
static NSImage *
SPArrow(BOOL left)
{
  NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(8, 10)]
    autorelease];
  NSBezierPath *path = [NSBezierPath bezierPath];

  [image lockFocus];
  [path moveToPoint: NSMakePoint(left ? 7 : 1, 0.5)];
  [path lineToPoint: NSMakePoint(left ? 7 : 1, 9.5)];
  [path lineToPoint: NSMakePoint(left ? 1 : 7, 5)];
  [path closePath];
  [[NSColor colorWithCalibratedWhite: 0.25 alpha: 1.0] set];
  [path fill];
  [image unlockFocus];
  return image;
}

@implementation SPBarView

+ (NSSegmentedControl *)arrowsWithOrigin:(NSPoint)origin
                                  target:(id)target
                                  action:(SEL)action
{
  NSSegmentedControl *arrows = [[[NSSegmentedControl alloc] initWithFrame:
    NSMakeRect(origin.x, origin.y, 2 * kSegmentWidth,
      METRICS_BUTTON_HEIGHT)] autorelease];
  NSInteger i;

  [arrows setSegmentCount: 2];
  for (i = 0; i < 2; i++)
    {
      [arrows setWidth: kSegmentWidth forSegment: i];
      [arrows setLabel: @"" forSegment: i];
      [arrows setImage: SPArrow(i == 0) forSegment: i];
    }
  [[arrows cell] setTrackingMode: NSSegmentSwitchTrackingMomentary];
  [arrows setTarget: target];
  [arrows setAction: action];
  return arrows;
}

- (id)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame: frame];
  if (self != nil)
    {
      NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
      NSString *name;

      /* The gradient marks the window being worked in. */
      for (name in [NSArray arrayWithObjects:
        NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
        NSWindowDidBecomeMainNotification, NSWindowDidResignMainNotification,
        nil])
        {
          [center addObserver: self selector: @selector(windowChanged:)
            name: name object: nil];
        }
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [super dealloc];
}

- (void)windowChanged:(NSNotification *)notification
{
  [self setNeedsDisplay: YES];
}

- (void)drawRect:(NSRect)dirtyRect
{
  if ([[self window] isKeyWindow] || [[self window] isMainWindow])
    {
      NSGradient *gradient = [[[NSGradient alloc]
        initWithStartingColor: [NSColor colorWithCalibratedWhite: 0.82
                                                           alpha: 1.0]
                  endingColor: [NSColor colorWithCalibratedWhite: 0.92
                                                           alpha: 1.0]]
        autorelease];

      [gradient drawInRect: [self bounds] angle: 90.0];
    }
  else
    {
      [[NSColor windowBackgroundColor] set];
      NSRectFill(dirtyRect);
    }
}

@end
