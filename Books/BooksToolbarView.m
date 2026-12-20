/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BooksToolbarView.h"

static const CGFloat BarHeight = 44.0;
static const CGFloat ControlHeight = 26.0;
static const CGFloat GroupGap = 14.0;
static const CGFloat BarEdge = 16.0;

// A plain NSView has no background color in GNUstep, hence the drawRect
// override.
@implementation BooksToolbarView

+ (CGFloat)barHeight
{
  return BarHeight;
}

+ (NSButton *)buttonWithTitle:(NSString *)title
                       target:(id)target
                       action:(SEL)action
                        width:(CGFloat)width
{
  NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, (BarHeight - ControlHeight) / 2.0,
                                                           width, ControlHeight)];
  [b setBezelStyle:NSRoundedBezelStyle];
  [b setTitle:title];
  [b setTarget:target];
  [b setAction:action];
  return b;
}

+ (NSSegmentedControl *)navigationControlWithTarget:(id)target
                                             action:(SEL)action
                                  previousToolTip:(NSString *)previousTip
                                      nextToolTip:(NSString *)nextTip
{
  static const CGFloat SegmentWidth = 28.0;
  NSSegmentedControl *control = [[NSSegmentedControl alloc]
      initWithFrame:NSMakeRect(0, (BarHeight - ControlHeight) / 2.0, SegmentWidth * 2, ControlHeight)];
  [control setSegmentCount:2];
  [control setImage:[NSImage imageNamed:@"BooksPrevious"] forSegment:0];
  [control setImage:[NSImage imageNamed:@"BooksNext"] forSegment:1];
  [control setWidth:SegmentWidth forSegment:0];
  [control setWidth:SegmentWidth forSegment:1];
  [[control cell] setTrackingMode:NSSegmentSwitchTrackingMomentary];
  [[control cell] setToolTip:previousTip forSegment:0];
  [[control cell] setToolTip:nextTip forSegment:1];
  [control setTarget:target];
  [control setAction:action];
  return control;
}

+ (void)setPrevious:(BOOL)previous next:(BOOL)next onNavigationControl:(NSSegmentedControl *)control
{
  if (previous != [control isEnabledForSegment:0] || next != [control isEnabledForSegment:1])
    {
      [control setEnabled:previous forSegment:0];
      [control setEnabled:next forSegment:1];
      [control setNeedsDisplay:YES];
    }
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  [nc removeObserver:self name:NSWindowDidBecomeKeyNotification object:nil];
  [nc removeObserver:self name:NSWindowDidResignKeyNotification object:nil];
  NSWindow *win = [self window];
  if (win != nil)
    {
      [nc addObserver:self selector:@selector(windowKeyChanged:)
                 name:NSWindowDidBecomeKeyNotification object:win];
      [nc addObserver:self selector:@selector(windowKeyChanged:)
                 name:NSWindowDidResignKeyNotification object:win];
    }
}

- (void)windowKeyChanged:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)drawRect:(NSRect)aRect
{
  // Match the bottom pixel of the eau window title-bar gradient so the toolbar
  // continues the system title bar seamlessly. The theme paints the active
  // (key) gradient 0.83 -> 0.63 (bottom row solid 0.63) and the inactive
  // gradient 0.92 -> 0.83 (bottom row solid 0.83); isActive tracks the key
  // window, exactly as the theme does (inputState == 0).
  BOOL active = [[self window] isKeyWindow];
  CGFloat g = active ? 0.63 : 0.83;
  [[NSColor colorWithCalibratedRed:g green:g blue:g alpha:1.0] setFill];
  NSRectFill(aRect);
}

// Every control shares one height and baseline so the theme can render
// adjacent (touching) controls as a single group.
- (void)layoutGroups
{
  CGFloat y = (BarHeight - ControlHeight) / 2.0;
  NSUInteger n = [_groups count];
  if (n == 0)
    {
      return;
    }
  CGFloat barW = [self bounds].size.width > 0 ? [self bounds].size.width : 940.0;

  CGFloat x = BarEdge;
  for (NSUInteger i = 0; i + 1 < n; i++)
    {
      for (NSView *v in _groups[i])
        {
          NSRect f = [v frame];
          f.origin.x = x;
          f.origin.y = y;
          f.size.height = ControlHeight;
          [v setFrame:f];
          x += f.size.width;
        }
      x += GroupGap;
    }

  NSArray<NSView *> *last = _groups[n - 1];
  CGFloat lastW = 0.0;
  for (NSView *v in last)
    {
      lastW += [v frame].size.width;
    }
  CGFloat lastX = barW - BarEdge - lastW;
  if (lastX < x)
    {
      lastX = x;   // keep clear of the packed groups if the bar is narrow
    }
  for (NSView *v in last)
    {
      NSRect f = [v frame];
      f.origin.x = lastX;
      f.origin.y = y;
      f.size.height = ControlHeight;
      [v setFrame:f];
      lastX += f.size.width;
    }
}

@end
