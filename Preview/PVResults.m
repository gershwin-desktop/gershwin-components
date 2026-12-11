/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVResults.h"
#import "PVStyle.h"

static const CGFloat PVResultsPad = 8;
static const CGFloat PVResultsRowHeight = 42;
static const CGFloat PVResultsInset = 8;

@implementation PVResultsView
{
  __unsafe_unretained id<PVResultsOwner> owner;
  NSInteger current;
}

- (id) initWithFrame: (NSRect)frame owner: (id<PVResultsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      current = -1;
    }
  return self;
}

- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) acceptsFirstResponder
{
  return [owner resultsCount] > 0;
}

- (NSRect) rowRect: (NSUInteger)i
{
  return NSMakeRect (PVResultsPad, PVResultsPad + i * PVResultsRowHeight,
                     [self bounds].size.width - 2 * PVResultsPad,
                     PVResultsRowHeight);
}

- (void) reload
{
  NSView *clip = [self superview];
  NSSize size = clip != nil ? [clip bounds].size : [self frame].size;

  size.height = MAX (size.height, 2 * PVResultsPad
                     + [owner resultsCount] * PVResultsRowHeight);
  [self setFrameSize: size];
  if (current >= (NSInteger) [owner resultsCount])
    {
      current = -1;
    }
  [self setNeedsDisplay: YES];
}

- (void) setCurrent: (NSInteger)index
{
  current = index;
  if (current >= 0 && current < (NSInteger) [owner resultsCount])
    {
      [self scrollRectToVisible: [self rowRect: current]];
    }
  [self setNeedsDisplay: YES];
}

/* The match in bold with as much around it as fits; what comes before
   gives way first, so the match itself always shows. */
- (void) drawContext: (NSString *)s match: (NSRange)m inRect: (NSRect)r
               color: (NSColor *)color
{
  NSFont *font = [PVStyle fontOfSize: 11 bold: NO];
  NSFont *bold = [PVStyle fontOfSize: 11 bold: YES];
  NSString *before, *found, *after;
  CGFloat x = NSMinX (r), w;
  NSUInteger cut = 0;

  if (m.location == NSNotFound || NSMaxRange (m) > [s length])
    {
      [PVStyle drawText: [PVStyle text: s fitting: r.size.width font: font]
                     at: r.origin font: font color: color];
      return;
    }
  found = [PVStyle text: [s substringWithRange: m]
                fitting: r.size.width font: bold];
  w = [PVStyle sizeOfText: found font: bold].width;
  before = [s substringToIndex: m.location];
  while (cut < [before length]
         && [PVStyle sizeOfText: before font: font].width + w
              > r.size.width * 0.8)
    {
      cut++;
      before = [@"…" stringByAppendingString:
                            [[s substringToIndex: m.location]
                              substringFromIndex: cut]];
    }
  after = [s substringFromIndex: NSMaxRange (m)];
  [PVStyle drawText: before at: NSMakePoint (x, NSMinY (r)) font: font
              color: color];
  x += [PVStyle sizeOfText: before font: font].width;
  [PVStyle drawText: found at: NSMakePoint (x, NSMinY (r)) font: bold
              color: [PVStyle text]];
  x += w;
  if (NSMaxX (r) - x > 8)
    {
      [PVStyle drawText: [PVStyle text: after fitting: NSMaxX (r) - x
                                  font: font]
                     at: NSMakePoint (x, NSMinY (r)) font: font color: color];
    }
}

- (void) drawRect: (NSRect)r
{
  NSFont *small = [PVStyle fontOfSize: 11 bold: NO];
  NSRect b = [self bounds];
  NSUInteger i, n = [owner resultsCount];

  [[PVStyle sidebar] set];
  NSRectFill (r);
  [[PVStyle line] set];
  NSRectFillUsingOperation (NSMakeRect (NSMaxX (b) - 1, NSMinY (r), 1,
                                        r.size.height),
                            NSCompositeSourceOver);
  if (n == 0)
    {
      NSFont *font = [PVStyle fontOfSize: 12 bold: NO];
      NSString *none = @"No Results";
      NSSize s = [PVStyle sizeOfText: none font: font];

      [PVStyle drawText: none
                     at: NSMakePoint (floor (NSMidX (b) - s.width / 2),
                                      PVResultsPad + 8)
                   font: font color: [PVStyle dim]];
      return;
    }
  for (i = 0; i < n; i++)
    {
      NSRect row = [self rowRect: i];
      NSRect inner = NSInsetRect (row, PVResultsInset, 0);
      NSRange m = NSMakeRange (NSNotFound, 0);
      NSString *context;

      if (!NSIntersectsRect (row, r))
        {
          continue;
        }
      if ((NSInteger) i == current)
        {
          [[PVStyle selection] set];
          [[NSBezierPath bezierPathWithRoundedRect: NSInsetRect (row, 0, 1)
                                           xRadius: 6 yRadius: 6] fill];
        }
      [PVStyle drawText: [owner resultsPageLabel: i]
                     at: NSMakePoint (NSMinX (inner), NSMinY (row) + 5)
                   font: small color: [PVStyle dim]];
      context = [owner resultsContext: i match: &m];
      [self drawContext: context match: m
                 inRect: NSMakeRect (NSMinX (inner), NSMinY (row) + 21,
                                     inner.size.width, 16)
                  color: [PVStyle text]];
    }
}

- (void) mouseDown: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger i = (NSInteger) floor ((p.y - PVResultsPad)
                                   / PVResultsRowHeight);

  [[self window] makeFirstResponder: self];
  if (i >= 0 && i < (NSInteger) [owner resultsCount])
    {
      [owner resultsChose: i];
    }
}

- (void) keyDown: (NSEvent *)event
{
  NSString *chars = [event charactersIgnoringModifiers];
  unichar c = [chars length] > 0 ? [chars characterAtIndex: 0] : 0;
  NSInteger n = (NSInteger) [owner resultsCount];

  if (c == NSUpArrowFunctionKey && n > 0)
    {
      [owner resultsChose: current > 0 ? current - 1 : 0];
    }
  else if (c == NSDownArrowFunctionKey && n > 0)
    {
      [owner resultsChose: current < n - 1 ? current + 1 : n - 1];
    }
  else
    {
      [super keyDown: event];
    }
}

@end
