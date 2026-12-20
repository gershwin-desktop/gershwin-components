/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ComicSpread.h"

@implementation ComicSpread

+ (NSRange)spreadAtIndex:(NSUInteger)index
               pageCount:(NSUInteger)count
                 twoPage:(BOOL)twoPage
                  isWide:(BOOL (^)(NSUInteger))isWide
{
  if (index >= count)
    {
      return NSMakeRange(0, 0);
    }
  if (!twoPage || index == 0 || index + 1 >= count || isWide(index) || isWide(index + 1))
    {
      return NSMakeRange(index, 1);
    }
  return NSMakeRange(index, 2);
}

+ (NSUInteger)nextStartFrom:(NSUInteger)index
                  pageCount:(NSUInteger)count
                    twoPage:(BOOL)twoPage
                     isWide:(BOOL (^)(NSUInteger))isWide
{
  NSRange r = [self spreadAtIndex:index pageCount:count twoPage:twoPage isWide:isWide];
  NSUInteger next = NSMaxRange(r);
  return next < count ? next : index;
}

// Spreads are fixed by the last page that stood alone before index: the
// cover, or a wide page.  The reader has to decode a page to learn whether
// it is wide, so only the few pages before index are looked at; with no such
// page in that window the pages are taken to pair up from page 1, as they do
// in a book without wide pages.
static const NSUInteger LookBack = 8;

+ (NSUInteger)previousStartFrom:(NSUInteger)index
                      pageCount:(NSUInteger)count
                        twoPage:(BOOL)twoPage
                         isWide:(BOOL (^)(NSUInteger))isWide
{
  if (index == 0)
    {
      return 0;
    }
  if (!twoPage)
    {
      return index - 1;
    }
  NSUInteger low = index > LookBack ? index - LookBack : 0;
  BOOL found = NO;
  NSUInteger anchor = 0;
  for (NSUInteger p = index - 1; ; p--)
    {
      if (p == 0 || isWide(p))
        {
          anchor = p;
          found = YES;
          break;
        }
      if (p <= low)
        {
          break;
        }
    }
  if (!found)
    {
      // Pairs start on odd pages: the one before index
      return (index - 1) % 2 == 1 ? index - 1 : index - 2;
    }
  NSUInteger i = anchor;
  NSUInteger previous = anchor;
  while (i < index)
    {
      previous = i;
      i = NSMaxRange([self spreadAtIndex:i pageCount:count twoPage:YES isWide:isWide]);
    }
  return previous;
}

@end
