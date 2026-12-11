/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLStatusDisplay.m - the parts of the now playing display keep clear
 * of each other and of its edges, in the toolbar (slim, 32 points) and
 * in the mini player (compact, two lines).  Picks fonts, so DISPLAY must
 * name a (private) X server. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SLStatusDisplay.h"

static BOOL inside(NSRect inner, NSRect outer, CGFloat margin)
{
  return NSContainsRect(NSInsetRect(outer, margin, margin), inner);
}

static BOOL apart(NSRect upper, NSRect lower, CGFloat gap)
{
  return NSMaxY(upper) + gap <= NSMinY(lower);
}

static void checkDisplay(SLStatusDisplay *d, NSString *what)
{
  SLStatusDisplayLayout l = [d displayLayout];
  NSRect b = [d bounds];
  CGFloat knob = [d knobRadius];
  BOOL slim = [d slim];
  NSRect text = slim ? l.title : NSUnionRect(l.title, l.subtitle);

  PASS(inside(text, b, 2), "%s: the text keeps off the edges", [what UTF8String]);
  PASS(inside(l.elapsed, b, 2) && inside(l.remaining, b, 2),
       "%s: the times keep off the edges", [what UTF8String]);
  PASS(apart(text, l.elapsed, 2) && apart(text, l.remaining, 2),
       "%s: the times sit below the text, not on it", [what UTF8String]);
  PASS(apart(text, NSInsetRect(l.bar, 0, -knob), 1),
       "%s: the knob does not reach into the text", [what UTF8String]);
  PASS(NSMaxY(l.bar) + knob <= NSMaxY(b) - 1 + 0.5,
       "%s: the knob stays inside the box", [what UTF8String]);
  PASS(NSMaxX(l.elapsed) + knob < NSMinX(l.bar) && NSMaxX(l.bar) + knob < NSMinX(l.remaining),
       "%s: the knob at either end clears the times", [what UTF8String]);
  PASS(NSWidth(l.bar) > NSWidth(b) / 2, "%s: the bar takes most of the width",
       [what UTF8String]);
  if (!slim) {
    PASS(apart(l.title, l.subtitle, 0), "%s: the second line is below the first",
         [what UTF8String]);
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  SLStatusDisplay *slim = [[[SLStatusDisplay alloc] initWithFrame:NSMakeRect(0, 0, 330, 32)] autorelease];
  [slim setSlim:YES];
  [slim setShowsPosition:YES];
  [slim setMaxValue:274];
  checkDisplay(slim, @"toolbar");

  SLStatusDisplay *mini = [[[SLStatusDisplay alloc] initWithFrame:NSMakeRect(0, 0, 230, 56)] autorelease];
  [mini setCompact:YES];
  [mini setShowsPosition:YES];
  [mini setMaxValue:274];
  checkDisplay(mini, @"mini player");

  [mini setMaxValue:4000];
  SLStatusDisplayLayout shortSong = [slim displayLayout];
  [slim setMaxValue:4000];
  PASS(NSWidth([slim displayLayout].elapsed) > NSWidth(shortSong.elapsed),
       "an hour-long song gets room for its hours");
  checkDisplay(slim, @"toolbar, long song");

  SLStatusDisplayLayout before = [slim displayLayout];
  [slim setValue:3000];
  PASS(NSEqualRects(before.bar, [slim displayLayout].bar), "the bar keeps its place while it plays");

  [mini setShowsPosition:NO];
  SLStatusDisplayLayout stream = [mini displayLayout];
  CGFloat above = NSMinY(stream.title);
  CGFloat below = NSMaxY([mini bounds]) - NSMaxY(stream.subtitle);
  PASS(fabs(above - below) <= 1, "without a position the two lines are centered");

  [pool release];
  return 0;
}
