/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVContents.h"
#import "PVPDFOutline.h"
#import "PVStyle.h"

static const CGFloat PVContentsPad = 8;
static const CGFloat PVContentsRowHeight = 24;
static const CGFloat PVContentsIndent = 14;
static const CGFloat PVContentsTriangle = 14;

@implementation PVContentsView
{
  __unsafe_unretained id<PVContentsOwner> owner;
  NSArray *items;
  NSMutableSet *opened;		/* entries showing their children */
  NSMutableArray *rows;		/* the entries shown, top to bottom */
  NSMutableArray *depths;
  NSMutableArray *pages;	/* each row's page now, -1 for none */
  NSInteger current;		/* the marked row, -1 for none */
  NSInteger currentPage;
}

- (id) initWithFrame: (NSRect)frame owner: (id<PVContentsOwner>)o
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      owner = o;
      items = @[];
      opened = [NSMutableSet set];
      rows = [NSMutableArray array];
      depths = [NSMutableArray array];
      pages = [NSMutableArray array];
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
  return [rows count] > 0;
}

/* The current row shows the theme's selection while this list has the
   keyboard, its gray one otherwise. */
- (BOOL) becomeFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (BOOL) resignFirstResponder
{
  [self setNeedsDisplay: YES];
  return YES;
}

- (BOOL) hasKeyboard
{
  return [[self window] firstResponder] == self
    && [[self window] isKeyWindow];
}

- (void) addRows: (NSArray *)list depth: (NSUInteger)depth
{
  for (PVPDFOutlineItem *item in list)
    {
      [rows addObject: item];
      [depths addObject: @(depth)];
      [pages addObject: @([owner contentsPageOfItem: item])];
      if ([opened containsObject: item])
        {
          [self addRows: [item children] depth: depth + 1];
        }
    }
}

- (void) openAsFileSays: (NSArray *)list
{
  for (PVPDFOutlineItem *item in list)
    {
      if ([item open] && [[item children] count] > 0)
        {
          [opened addObject: item];
        }
      [self openAsFileSays: [item children]];
    }
}

- (void) setItems: (NSArray *)list
{
  items = [list copy];
  [opened removeAllObjects];
  [self openAsFileSays: items];
  [self reload];
}

- (NSRect) rowRect: (NSUInteger)i
{
  return NSMakeRect (PVContentsPad,
                     PVContentsPad + i * PVContentsRowHeight,
                     [self bounds].size.width - 2 * PVContentsPad,
                     PVContentsRowHeight);
}

- (CGFloat) indentOfRow: (NSUInteger)i
{
  return PVContentsPad + 4
    + [[depths objectAtIndex: i] unsignedIntegerValue] * PVContentsIndent;
}

/* The row of the section page is in: the last shown entry that starts
   on it or before it, so a section wins over its chapter when both
   start on the same page. */
- (void) markCurrent
{
  NSInteger best = -1, bestPage = -1;
  NSUInteger i;

  for (i = 0; i < [rows count]; i++)
    {
      NSInteger p = [[pages objectAtIndex: i] integerValue];

      if (p >= 0 && p <= currentPage && p >= bestPage)
        {
          best = (NSInteger) i;
          bestPage = p;
        }
    }
  if (best != current)
    {
      current = best;
      if (current >= 0)
        {
          [self scrollRectToVisible: [self rowRect: current]];
        }
      [self setNeedsDisplay: YES];
    }
}

- (void) reload
{
  NSView *clip = [self superview];
  NSSize size = clip != nil ? [clip bounds].size : [self frame].size;

  [rows removeAllObjects];
  [depths removeAllObjects];
  [pages removeAllObjects];
  [self addRows: items depth: 0];
  size.height = MAX (size.height, 2 * PVContentsPad
                     + [rows count] * PVContentsRowHeight);
  [self setFrameSize: size];
  current = -1;
  [self markCurrent];
  [self setNeedsDisplay: YES];
}

- (void) setCurrentPage: (NSInteger)page
{
  /* Scrolling within the page keeps the entry chosen, also when it
     shares the page with another. */
  if (page == currentPage)
    {
      return;
    }
  currentPage = page;
  [self markCurrent];
}

- (void) drawRect: (NSRect)r
{
  NSFont *font = [PVStyle fontOfSize: 12 bold: NO];
  NSFont *small = [PVStyle fontOfSize: 11 bold: NO];
  NSRect b = [self bounds];
  BOOL active = [self hasKeyboard];
  NSUInteger i;

  [[PVStyle sidebar] set];
  NSRectFill (r);
  /* The edge toward the pages. */
  [[PVStyle line] set];
  NSRectFill (NSMakeRect (NSMaxX (b) - 1, NSMinY (r), 1, r.size.height));
  if ([rows count] == 0)
    {
      NSString *none = @"No Table of Contents";
      NSSize s = [PVStyle sizeOfText: none font: font];

      [PVStyle drawText: none
                     at: NSMakePoint (floor (NSMidX (b) - s.width / 2),
                                      PVContentsPad + 8)
                   font: font color: [PVStyle dim]];
      return;
    }
  for (i = 0; i < [rows count]; i++)
    {
      PVPDFOutlineItem *item = [rows objectAtIndex: i];
      NSRect row = [self rowRect: i];
      NSInteger page = [[pages objectAtIndex: i] integerValue];
      CGFloat x = [self indentOfRow: i];
      CGFloat right = NSMaxX (row) - 6;
      NSString *number, *title;
      NSSize ns;
      BOOL on = ((NSInteger) i == current);
      NSColor *color = on ? [PVStyle selectedTextActive: active]
        : [PVStyle text];

      if (!NSIntersectsRect (row, r))
        {
          continue;
        }
      if (on)
        {
          [[PVStyle selectionActive: active] set];
          NSRectFill (row);
        }
      if ([[item children] count] > 0)
        {
          /* The theme draws the triangle, as for any disclosure
             button: right when closed, down when open. */
          static NSButtonCell *triangle = nil;

          if (triangle == nil)
            {
              triangle = [[NSButtonCell alloc] initTextCell: @""];
              [triangle setButtonType: NSOnOffButton];
              [triangle setBezelStyle: NSDisclosureBezelStyle];
            }
          [triangle setState: [opened containsObject: item] ? NSOnState
                                                            : NSOffState];
          [triangle drawWithFrame: NSMakeRect (x - 2, floor (NSMidY (row)
                                                              - 7), 14, 14)
                           inView: self];
        }
      x += PVContentsTriangle;
      if (page >= 0)
        {
          number = [NSString stringWithFormat: @"%ld", (long) page + 1];
          ns = [PVStyle sizeOfText: number font: small];
          right -= ns.width;
          [PVStyle drawText: number
                         at: NSMakePoint (right, NSMidY (row) - ns.height / 2)
                       font: small color: on ? color : [PVStyle dim]];
          right -= 6;
        }
      title = [PVStyle text: [item title] fitting: MAX (0, right - x)
                       font: font];
      [PVStyle drawText: title
                     at: NSMakePoint (x, NSMidY (row)
                                         - [PVStyle sizeOfText: title
                                                          font: font].height
                                           / 2)
                   font: font
                  color: page >= 0 || on ? color : [PVStyle faint]];
    }
}

- (void) toggleRow: (NSUInteger)i
{
  PVPDFOutlineItem *item = [rows objectAtIndex: i];

  if ([opened containsObject: item])
    {
      [opened removeObject: item];
    }
  else
    {
      [opened addObject: item];
    }
  [self reload];
}

- (void) chooseRow: (NSUInteger)i
{
  if ([[pages objectAtIndex: i] integerValue] < 0)
    {
      NSBeep ();
      return;
    }
  [owner contentsChose: [rows objectAtIndex: i]];
  /* Of entries on the same page, the one chosen stays marked. */
  current = (NSInteger) i;
  [self scrollRectToVisible: [self rowRect: i]];
  [self setNeedsDisplay: YES];
}

- (void) mouseDown: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSInteger i = (NSInteger) floor ((p.y - PVContentsPad)
                                   / PVContentsRowHeight);

  [[self window] makeFirstResponder: self];
  if (i < 0 || i >= (NSInteger) [rows count])
    {
      return;
    }
  if ([[[rows objectAtIndex: i] children] count] > 0
      && p.x < [self indentOfRow: i] + PVContentsTriangle)
    {
      [self toggleRow: i];
      return;
    }
  [self chooseRow: i];
}

/* Up and Down go through the entries that have a page, as clicking them
   would; Right and Left open and close the marked entry. */
- (void) keyDown: (NSEvent *)event
{
  NSString *chars = [event charactersIgnoringModifiers];
  unichar c = [chars length] > 0 ? [chars characterAtIndex: 0] : 0;
  NSInteger i, step = 0;

  if (c == NSUpArrowFunctionKey)
    {
      step = -1;
    }
  else if (c == NSDownArrowFunctionKey)
    {
      step = 1;
    }
  else if ((c == NSRightArrowFunctionKey || c == NSLeftArrowFunctionKey)
           && current >= 0)
    {
      PVPDFOutlineItem *item = [rows objectAtIndex: current];
      BOOL on = [opened containsObject: item];

      if ([[item children] count] > 0
          && on == (c == NSLeftArrowFunctionKey))
        {
          [self toggleRow: current];
        }
      return;
    }
  else
    {
      [super keyDown: event];
      return;
    }
  for (i = current + step; i >= 0 && i < (NSInteger) [rows count];
       i += step)
    {
      if ([[pages objectAtIndex: i] integerValue] >= 0)
        {
          [self chooseRow: i];
          return;
        }
    }
}

@end
