/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BookshelfView.h"


int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* The document view is flipped so that it lays out from the top and the
   * scroll origin does not depend on the fractional visible height. */
  {
    BookshelfView *v = [[BookshelfView alloc]
        initWithFrame:NSMakeRect(0, 0, 400, 300)];
    PASS([v isFlipped], "bookshelf view is flipped");
  }

  /* Row 0 is at the top: smaller y than row 1, books of row 0 first. */
  {
    NSArray *r = [BookshelfView bookFramesForCount:20 width:400.0];
    NSInteger perRow = [BookshelfView booksPerRowForWidth:400.0];
    PASS(perRow >= 2 && perRow < 20, "several columns fit at width 400");
    NSRect first = [r[0] rectValue];
    NSRect nextRow = [r[perRow] rectValue];
    PASS(NSMaxY(first) < NSMaxY(nextRow), "second row lies below the first");
    PASS(NSMinY(first) >= 0.0 && NSMinY(first) < 100.0,
         "first shelf starts near the top of the document");
    PASS(NSMaxY(first) <= [BookshelfView shelfHeight], "first shelf ends within its first row");
  }

  /* Positions depend only on the width, not on the height or on history. */
  {
    NSArray *a = [BookshelfView bookFramesForCount:20 width:517.3];
    NSArray *b = [BookshelfView bookFramesForCount:20 width:517.3];
    PASS_EQUAL(a, b, "same width gives the same positions");
    NSArray *c = [BookshelfView bookFramesForCount:20 width:517.9];
    PASS_EQUAL(a, c, "positions are stable while the column count is stable");
  }

  /* The view lays itself out again when the width changes, keeping
   * row 0 at the top whatever the frame height. */
  {
    BookshelfView *v = [[BookshelfView alloc]
        initWithFrame:NSMakeRect(0, 0, 400, 300)];
    NSMutableArray *books = [NSMutableArray array];
    for (int i = 0; i < 12; i++)
      [books addObject:[NSNull null]]; /* layout only counts books */
    [v setBooks:books];
    NSRect r0 = [v rectForBookAtIndex:0];
    [v setFrameSize:NSMakeSize(401, 900)];
    PASS_EQUAL([NSValue valueWithRect:r0],
               [NSValue valueWithRect:[v rectForBookAtIndex:0]],
               "growing height does not move the books");
    [v setFrameSize:NSMakeSize(1700, 300)];
    PASS(NSMaxY([v rectForBookAtIndex:11]) == NSMaxY(r0),
         "wider view puts all 12 books on the first row");
  }

  /* Covers stand on their board and keep clear of the next shelf; the
   * columns are centered, so the margins left and right are equal. */
  {
    NSArray *r = [BookshelfView bookFramesForCount:6 width:700.0];
    NSInteger perRow = [BookshelfView booksPerRowForWidth:700.0];
    NSRect first = [r[0] rectValue];
    NSRect last = [r[perRow - 1] rectValue];
    PASS(fabs(NSMinX(first) - (700.0 - NSMaxX(last))) <= 1.0, "the row is centered");
    PASS(NSMinX([r[1] rectValue]) - NSMaxX(first) >= 24.0, "covers have room between them");
    PASS(NSMinY(first) >= 20.0, "there is room above the covers");
    if ((NSInteger)[r count] > perRow)
      {
        NSRect below = [r[perRow] rectValue];
        PASS(NSMinY(below) - NSMaxY(first) >= 60.0, "the board and the captions fit between shelves");
      }
  }

  [arp release];
  return 0;
}
