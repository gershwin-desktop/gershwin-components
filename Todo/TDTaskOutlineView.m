/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TDTaskOutlineView.h"
#import "TDTexture.h"

@implementation TDTaskOutlineView

- (void)dealloc
{
  [_emptyMessage release];
  [super dealloc];
}

- (void)setEmptyMessage: (NSString *)message
{
  ASSIGNCOPY(_emptyMessage, message);
  [self setNeedsDisplay: YES];
}

- (void)drawRect: (NSRect)rect
{
  NSDictionary *attributes;
  NSRect visible;
  NSSize size;

  [super drawRect: rect];
  if ([self numberOfRows] > 0 || [_emptyMessage length] == 0)
    {
      return;
    }
  attributes = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSFont systemFontOfSize: 13.0], NSFontAttributeName,
    [NSColor colorWithCalibratedWhite: 0.45 alpha: 1.0], NSForegroundColorAttributeName,
    nil];
  visible = [self visibleRect];
  size = [_emptyMessage sizeWithAttributes: attributes];
  [_emptyMessage drawAtPoint: NSMakePoint(floor(NSMidX(visible) - size.width / 2.0),
                                          floor(NSMidY(visible) - size.height / 2.0))
              withAttributes: attributes];
}

- (void)drawBackgroundInClipRect: (NSRect)clipRect
{
  [TDTexture paintLeatherInRect: [self bounds]];
}

- (void)highlightSelectionInClipRect: (NSRect)clipRect
{
  NSIndexSet *rows = [self selectedRowIndexes];
  NSUInteger row = [rows firstIndex];
  NSColor *tint = [NSColor colorWithCalibratedRed: 0.92 green: 0.68 blue: 0.28 alpha: 1.0];

  while (row != NSNotFound)
    {
      NSRect rowRect = [self rectOfRow: row];

      if (NSIntersectsRect(rowRect, clipRect))
        {
          [TDTexture paintSelectionInRect: rowRect tint: tint];
        }
      row = [rows indexGreaterThanIndex: row];
    }
}

@end
