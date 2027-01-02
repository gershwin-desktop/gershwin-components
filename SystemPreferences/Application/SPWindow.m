/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPWindow.h"
#import "SPSlide.h"

static const NSTimeInterval kFrameInterval = 1.0 / 60.0;

@implementation SPWindow

/* The toolkit would move a window that does not fit the screen; here the top
 * never moves, the height is clamped instead. */
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen
{
  return frame;
}

/* A saved frame gives the bottom edge and a height, and the window keeps
 * its own height; what has to come back is the top, which depends on the
 * pane that happened to show. */
- (void)setFrameFromString:(NSString *)string
{
  NSArray *fields = [string componentsSeparatedByString: @" "];
  NSRect frame;

  [super setFrameFromString: string];
  if ([fields count] < 4)
    {
      return;
    }
  frame = [self frame];
  frame.origin.y += [[fields objectAtIndex: 3] doubleValue] - NSHeight(frame);
  [self setFrame: frame display: [self isVisible]];
}

- (void)stopSliding
{
  [_timer invalidate];
  _timer = nil;
}

- (void)slideStep:(NSTimer *)timer
{
  double done = ([NSDate timeIntervalSinceReferenceDate] - _began) / _duration;

  if (done >= 1.0)
    {
      done = 1.0;
      [self stopSliding];
    }
  [self setFrame: SPSlideFrame(_start, _target, done) display: YES];
}

- (void)slideToContentHeight:(CGFloat)height animate:(BOOL)animate
{
  NSRect frame = [self frame];
  /* Title bar and any menu are in the frame but not in the content. */
  CGFloat scale = [self userSpaceScaleFactor];
  CGFloat decoration = NSHeight(frame)
    - NSHeight([[self contentView] frame]) * scale;
  CGFloat bottom = NSMinY([[self screen] ? [self screen]
    : [NSScreen mainScreen] visibleFrame]);
  CGFloat target = height * scale + decoration;

  [self stopSliding];
  /* A window not yet on screen has no place, so nothing limits its height. */
  if ([self isVisible])
    {
      target = SPClampedHeight(frame, target, bottom);
    }
  if (!animate || ![self isVisible] || target == NSHeight(frame))
    {
      [self setFrame: SPFrameWithHeight(frame, target) display: YES];
      return;
    }
  _start = frame;
  _target = target;
  _began = [NSDate timeIntervalSinceReferenceDate];
  _duration = MIN(0.35, 0.15 + fabs(target - NSHeight(frame)) / 2000.0);
  _timer = [NSTimer timerWithTimeInterval: kFrameInterval
                                   target: self
                                 selector: @selector(slideStep:)
                                 userInfo: nil
                                  repeats: YES];
  /* Also while a button or slider tracks the pointer; GNUstep does not run
   * timers added for the common modes. */
  [[NSRunLoop currentRunLoop] addTimer: _timer forMode: NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: _timer
                               forMode: NSEventTrackingRunLoopMode];
}

- (void)close
{
  [self stopSliding];
  [super close];
}

@end
