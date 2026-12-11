/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * PVPage and PVPageList: an edited PDF is a list of pages, each a page of
 * some open file turned by some quarters. Every page operation (move,
 * turn, delete, insert) makes a new list from the old one and leaves the
 * old one alone, so undo is going back to the old list. Foundation only.
 */

#ifndef _PV_PAGE_LIST_H_
#define _PV_PAGE_LIST_H_

#import <Foundation/Foundation.h>

@class PVPDFFile;

/* A page as it is in the edited document. Immutable: turning a page
   makes another PVPage. */
@interface PVPage : NSObject
@property (nonatomic, readonly) PVPDFFile *file;
@property (nonatomic, readonly) NSUInteger index;	/* in the file */
@property (nonatomic, readonly) int quarters;	/* added, clockwise, 0-3 */

+ (PVPage *) pageWithFile: (PVPDFFile *)file index: (NSUInteger)index
                 quarters: (int)quarters;
- (PVPage *) pageTurnedBy: (int)quarters;
@end

@interface PVPageList : NSObject

/* Each page of the file once, unturned; count pages when the file's
   structure couldn't be read (Poppler counted them). */
+ (NSArray *) pagesOfFile: (PVPDFFile *)file count: (NSUInteger)count;

/* The pages at indexes, taken out and put back in their order before
   the page that was at `before` (the count for the end). *moved: where
   they are now. */
+ (NSArray *) pages: (NSArray *)pages
     movingIndexes: (NSIndexSet *)indexes
            before: (NSUInteger)before
          newIndexes: (NSIndexSet **)moved;

/* The pages at indexes turned quarters clockwise (negative: the other
   way). */
+ (NSArray *) pages: (NSArray *)pages
     turningIndexes: (NSIndexSet *)indexes
                 by: (int)quarters;

+ (NSArray *) pages: (NSArray *)pages removingIndexes: (NSIndexSet *)indexes;

/* inserted before the page at index (the count for the end). *added:
   where they are now. */
+ (NSArray *) pages: (NSArray *)pages
          inserting: (NSArray *)inserted
            atIndex: (NSUInteger)index
         newIndexes: (NSIndexSet **)added;

/* The pages at indexes, in order. */
+ (NSArray *) pages: (NSArray *)pages atIndexes: (NSIndexSet *)indexes;
@end

#endif
