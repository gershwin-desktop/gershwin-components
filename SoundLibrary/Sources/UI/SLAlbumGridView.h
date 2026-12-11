/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLAlbumGridView_h
#define SLAlbumGridView_h

#import <AppKit/AppKit.h>

@class SLAlbumGridView;

@protocol SLAlbumGridViewDelegate <NSObject>
/// The cover at INDEX; nil while there is none to show yet.
- (NSImage *)albumGridView:(SLAlbumGridView *)view imageForAlbumAtIndex:(NSUInteger)index;
@optional
/// The covers chosen changed by a click or a key.
- (void)albumGridViewSelectionDidChange:(SLAlbumGridView *)view;
/// Double click on a cover: play what it stands for.
- (void)albumGridView:(SLAlbumGridView *)view playAlbumAtIndex:(NSUInteger)index;
/// Return or Enter: play what is chosen.
- (void)albumGridViewPlaySelection:(SLAlbumGridView *)view;
/// The covers about to be drawn, so their pictures can be asked for.
- (void)albumGridView:(SLAlbumGridView *)view willShowItemsInRange:(NSRange)range;
@end

/**
 * Covers in a grid, title and subtitle beneath each and a badge on its
 * corner where it has one, filling the width of the scroll view it sits
 * in.  The items are SLCoverItem objects: albums, podcasts or stations.
 */
@interface SLAlbumGridView : NSView
@property (nonatomic, weak) id<SLAlbumGridViewDelegate> delegate;
/// SLCoverItem objects.
@property (nonatomic, copy) NSArray *items;
/// Command and Shift clicks choose more than one cover.
@property (nonatomic, assign) BOOL allowsMultipleSelection;
/// The first cover chosen, NSNotFound for none.
@property (nonatomic, readonly) NSUInteger selectedIndex;
@property (nonatomic, readonly) NSIndexSet *selectedIndexes;
@property (nonatomic, copy) NSString *emptyMessage;
/// Chooses covers without telling the delegate.
- (void)selectIndexes:(NSIndexSet *)indexes;
- (void)scrollSelectionToVisible;
/// Takes the width of the scroll view again after it was resized.
- (void)fitToScrollView;
/// Redraws the cover at INDEX (its picture arrived).
- (void)reloadItemAtIndex:(NSUInteger)index;
@end

#endif /* SLAlbumGridView_h */
