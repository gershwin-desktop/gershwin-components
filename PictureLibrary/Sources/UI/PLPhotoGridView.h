/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLPhotoGridView_h
#define PLPhotoGridView_h

#import <AppKit/AppKit.h>

/// Photo IDs on the pasteboard (a property list array of numbers), for
/// dragging photos to albums.
extern NSString *const PLPhotoIDsPboardType;

@class PLPhotoGridView;

@protocol PLPhotoGridDataSource <NSObject>
- (NSUInteger)numberOfItemsInGridView:(PLPhotoGridView *)grid;
/// The picture of item INDEX; nil while it is being read.
- (NSImage *)gridView:(PLPhotoGridView *)grid imageForItem:(NSUInteger)index;
/// The shape of the item's picture, known before the picture is.
- (NSSize)gridView:(PLPhotoGridView *)grid sizeOfItem:(NSUInteger)index;
@optional
/// Lines under the picture; nil for none.
- (NSString *)gridView:(PLPhotoGridView *)grid titleOfItem:(NSUInteger)index;
- (NSString *)gridView:(PLPhotoGridView *)grid subtitleOfItem:(NSUInteger)index;
/// Stars under the picture, 0 for none.
- (NSInteger)gridView:(PLPhotoGridView *)grid ratingOfItem:(NSUInteger)index;
/// Skimming: how many pictures the item holds, and each of them.
- (NSUInteger)gridView:(PLPhotoGridView *)grid skimCountOfItem:(NSUInteger)index;
- (NSImage *)gridView:(PLPhotoGridView *)grid imageForItem:(NSUInteger)index skim:(NSUInteger)skim;
- (NSSize)gridView:(PLPhotoGridView *)grid sizeOfItem:(NSUInteger)index skim:(NSUInteger)skim;
/// The item's picture is drawn faded (a photo imported already).
- (BOOL)gridView:(PLPhotoGridView *)grid dimsItem:(NSUInteger)index;
/// A word in a small label on the picture's lower right; nil for none.
- (NSString *)gridView:(PLPhotoGridView *)grid badgeOfItem:(NSUInteger)index;
@end

@protocol PLPhotoGridDelegate <NSObject>
@optional
- (void)gridViewSelectionDidChange:(PLPhotoGridView *)grid;
/// Double click or Return on an item (SKIM is the picture skimmed to,
/// NSNotFound when not skimming).
- (void)gridView:(PLPhotoGridView *)grid openItem:(NSUInteger)index skim:(NSUInteger)skim;
/// Delete or Backspace.
- (void)gridViewDeleteSelection:(PLPhotoGridView *)grid;
/// The photo IDs and files that dragging ITEMS carries; nil not to drag.
- (NSArray *)gridView:(PLPhotoGridView *)grid photoIDsForItems:(NSIndexSet *)items;
- (NSArray *)gridView:(PLPhotoGridView *)grid filesForItems:(NSIndexSet *)items;
/// Files dropped on the grid from elsewhere.
- (BOOL)gridView:(PLPhotoGridView *)grid importFiles:(NSArray *)paths;
@end

/**
 * Pictures in even rows and columns filling the width of the scroll
 * view it is in, at a size the bottom bar's slider sets.  Only what is
 * in view is drawn or asked for, so it scrolls through thousands.
 * Choose with clicks (Shift for a range, Command for one more) or by
 * dragging a rectangle.  Items that hold several pictures (events) show
 * them one after the other as the pointer moves across them.
 */
@interface PLPhotoGridView : NSView

@property (nonatomic, weak) id<PLPhotoGridDataSource> dataSource;
@property (nonatomic, weak) id<PLPhotoGridDelegate> delegate;
/// The side of the square each picture is fitted into.
@property (nonatomic, assign) CGFloat thumbnailSize;
/// Lines of captions under each picture (0, 1 or 2) and whether a line
/// of stars is kept free.
@property (nonatomic, assign) NSUInteger captionLines;
@property (nonatomic, assign) BOOL showsRatings;
@property (nonatomic, copy) NSString *emptyMessage;
@property (nonatomic, readonly) NSIndexSet *selectedIndexes;

/// The count or the items changed.
- (void)reloadData;
/// Redraws the items showing a picture that arrived.
- (void)reloadItems:(NSIndexSet *)items;
- (void)selectIndexes:(NSIndexSet *)indexes;
- (void)scrollItemToVisible:(NSUInteger)index;
/// Takes the scroll view's width again.
- (void)fitToScrollView;
/// The items in view.
- (NSRange)visibleItems;
/// Where item INDEX's picture is drawn, in window coordinates, for
/// zooming from it.
- (NSRect)windowRectOfItem:(NSUInteger)index;

@end

#endif /* PLPhotoGridView_h */
