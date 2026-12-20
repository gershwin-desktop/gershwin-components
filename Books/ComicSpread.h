/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Which pages of a comic are on screen together.  In single mode every
 * page stands alone.  In two-page mode the cover (page 0) and any wide page
 * (a double-page image) stand alone, and the pages between pair up.
 * Foundation only: the reader supplies whether a page is wide.
 */
@interface ComicSpread : NSObject

/// The pages shown when the page at index is the first of the spread.
+ (NSRange)spreadAtIndex:(NSUInteger)index
               pageCount:(NSUInteger)count
                 twoPage:(BOOL)twoPage
                  isWide:(BOOL (^)(NSUInteger page))isWide;

/// The first page of the spread after the one starting at index; index when
/// it is the last.
+ (NSUInteger)nextStartFrom:(NSUInteger)index
                  pageCount:(NSUInteger)count
                    twoPage:(BOOL)twoPage
                     isWide:(BOOL (^)(NSUInteger page))isWide;

/// The first page of the spread before the one starting at index; 0 at the start.
+ (NSUInteger)previousStartFrom:(NSUInteger)index
                      pageCount:(NSUInteger)count
                        twoPage:(BOOL)twoPage
                         isWide:(BOOL (^)(NSUInteger page))isWide;

@end
