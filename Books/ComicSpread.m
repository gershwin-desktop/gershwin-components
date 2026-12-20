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

// Pages pair up from page 1, so a spread that does not start at page 1
// starts one or two pages back; the answer is found by walking forward from
// the last wide page or the cover, which never needs more than the pages
// before index.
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
  NSUInteger i = 0;
  NSUInteger previous = 0;
  while (i < index)
    {
      previous = i;
      NSRange r = [self spreadAtIndex:i pageCount:count twoPage:YES isWide:isWide];
      i = NSMaxRange(r);
    }
  return previous;
}

@end
