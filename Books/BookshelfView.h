/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "LibraryBook.h"

@protocol BookshelfViewDelegate <NSObject>
- (void)bookshelfDidRequestOpen:(LibraryBook *)book;
- (void)bookshelfDidRequestAddFiles:(NSArray<NSString *> *)paths;
- (void)bookshelfDidRequestDelete:(LibraryBook *)book;
- (void)bookshelfSelectionDidChange;
@end

@interface BookshelfView : NSView

@property (nonatomic, weak) id<BookshelfViewDelegate> delegate;
@property (nonatomic, copy) NSArray<LibraryBook *> *books;
@property (nonatomic, assign) NSInteger selectedIndex;

+ (NSInteger)booksPerRowForWidth:(CGFloat)w;
+ (CGFloat)contentHeightForCount:(NSInteger)count width:(CGFloat)w;
// The largest cover each book can have, which the cover is fitted into
+ (NSArray<NSValue *> *)bookFramesForCount:(NSInteger)count width:(CGFloat)w;
// The height of one shelf, with its covers, board and captions
+ (CGFloat)shelfHeight;

- (void)reloadData;
// Where the book's cover is drawn
- (NSRect)rectForBookAtIndex:(NSInteger)index;

@end
