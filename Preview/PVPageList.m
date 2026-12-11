/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPageList.h"

@implementation PVPage

+ (PVPage *) pageWithFile: (PVPDFFile *)file index: (NSUInteger)index
                 quarters: (int)quarters
{
  PVPage *p = [[self alloc] init];

  p->_file = file;
  p->_index = index;
  p->_quarters = ((quarters % 4) + 4) % 4;
  return p;
}

- (PVPage *) pageTurnedBy: (int)q
{
  return [PVPage pageWithFile: _file index: _index quarters: _quarters + q];
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"<page %lu +%d>",
                   (unsigned long) _index + 1, _quarters * 90];
}

@end

/* The indexes that name a page of a list of count pages. */
static NSIndexSet *
PVIndexesBelow (NSIndexSet *indexes, NSUInteger count)
{
  NSMutableIndexSet *kept = [indexes mutableCopy];

  if (count < NSNotFound)
    {
      [kept removeIndexesInRange: NSMakeRange (count, NSNotFound - count)];
    }
  return kept;
}

@implementation PVPageList

+ (NSArray *) pagesOfFile: (PVPDFFile *)file count: (NSUInteger)count
{
  NSMutableArray *pages = [NSMutableArray arrayWithCapacity: count];
  NSUInteger i;

  for (i = 0; i < count; i++)
    {
      [pages addObject: [PVPage pageWithFile: file index: i quarters: 0]];
    }
  return pages;
}

+ (NSArray *) pages: (NSArray *)pages
     movingIndexes: (NSIndexSet *)indexes
            before: (NSUInteger)before
          newIndexes: (NSIndexSet **)moved
{
  NSMutableArray *result = [pages mutableCopy];
  NSArray *taken;
  NSUInteger at;

  indexes = PVIndexesBelow (indexes, [pages count]);
  before = MIN (before, [pages count]);
  taken = [pages objectsAtIndexes: indexes];
  /* Where `before` ends up once the moved pages are out. */
  at = before - [indexes countOfIndexesInRange: NSMakeRange (0, before)];
  [result removeObjectsAtIndexes: indexes];
  [result insertObjects: taken
              atIndexes: [NSIndexSet indexSetWithIndexesInRange:
                                       NSMakeRange (at, [taken count])]];
  if (moved != NULL)
    {
      *moved = [NSIndexSet indexSetWithIndexesInRange:
                             NSMakeRange (at, [taken count])];
    }
  return result;
}

+ (NSArray *) pages: (NSArray *)pages
     turningIndexes: (NSIndexSet *)indexes
                 by: (int)quarters
{
  NSMutableArray *result = [pages mutableCopy];

  [indexes enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
      if (i < [result count])
        {
          result[i] = [result[i] pageTurnedBy: quarters];
        }
    }];
  return result;
}

+ (NSArray *) pages: (NSArray *)pages removingIndexes: (NSIndexSet *)indexes
{
  NSMutableArray *result = [pages mutableCopy];

  [result removeObjectsAtIndexes: PVIndexesBelow (indexes, [pages count])];
  return result;
}

+ (NSArray *) pages: (NSArray *)pages
          inserting: (NSArray *)inserted
            atIndex: (NSUInteger)index
         newIndexes: (NSIndexSet **)added
{
  NSMutableArray *result = [pages mutableCopy];
  NSIndexSet *where;

  index = MIN (index, [pages count]);
  where = [NSIndexSet indexSetWithIndexesInRange:
                        NSMakeRange (index, [inserted count])];
  [result insertObjects: inserted atIndexes: where];
  if (added != NULL)
    {
      *added = where;
    }
  return result;
}

+ (NSArray *) pages: (NSArray *)pages atIndexes: (NSIndexSet *)indexes
{
  return [pages objectsAtIndexes: PVIndexesBelow (indexes, [pages count])];
}

@end
