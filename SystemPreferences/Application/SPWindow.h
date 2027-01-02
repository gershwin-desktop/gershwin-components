/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/*
 * The preferences window.  It changes height only by sliding its bottom edge.
 */
@interface SPWindow : NSWindow
{
  NSTimer *_timer;
  NSRect _start;
  CGFloat _target;
  NSTimeInterval _began;
  NSTimeInterval _duration;
}

/* Slides the bottom edge until the content view has this height; a running
 * slide is redirected from where it is. */
- (void)slideToContentHeight:(CGFloat)height animate:(BOOL)animate;

@end
