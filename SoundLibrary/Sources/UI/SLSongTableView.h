/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLSongTableView_h
#define SLSongTableView_h

#import <AppKit/AppKit.h>

@class SLSongTableView;

@protocol SLSongTableViewActions <NSObject>
@optional
/// Return or Enter: play the selection.
- (void)songTableViewPlaySelection:(SLSongTableView *)table;
/// Delete or Backspace.
- (void)songTableViewDeleteSelection:(SLSongTableView *)table;
/// Space: play or pause.
- (void)songTableViewTogglePlay:(SLSongTableView *)table;
/// A click on the rating column set the stars of a row.
- (void)songTableView:(SLSongTableView *)table setStars:(NSInteger)stars forRow:(NSInteger)row;
/// The rows of the group (an album) a row belongs to; NSNotFound for none.
- (NSRange)songTableView:(SLSongTableView *)table rowsOfGroupAtRow:(NSInteger)row;
/// Draws the picture of the group a row belongs to into RECT, the
/// group's part of the group column.
- (void)songTableView:(SLSongTableView *)table drawGroupAtRow:(NSInteger)row inRect:(NSRect)rect;
/// A click (COUNT 1) or double-click on the picture of a row's group.
- (void)songTableView:(SLSongTableView *)table clickedGroupAtRow:(NSInteger)row count:(NSInteger)count;
@end

/**
 * The song list: a table that says in gray, centered, why it is empty,
 * sets ratings with a click on the stars, and takes the keys a song list
 * is driven by.
 */
@interface SLSongTableView : NSTableView
@property (nonatomic, weak) id<SLSongTableViewActions> actions;
/// Shown while the table has no rows; nil for none.
@property (nonatomic, copy) NSString *emptyMessage;
/// The column one picture spans each group's rows in, nil for none.
@property (nonatomic, copy) NSString *groupColumnIdentifier;
/// The identifier of the column whose clicks set ratings.
@property (nonatomic, copy) NSString *ratingColumnIdentifier;
@end

/// Draws a 0-5 star rating; empty places show as dots in a selected row.
@interface SLRatingCell : NSTextFieldCell
/// The stars for a click at x within a cell of the width.
+ (NSInteger)starsForClickAt:(CGFloat)x width:(CGFloat)width;
@end

#endif /* SLSongTableView_h */
