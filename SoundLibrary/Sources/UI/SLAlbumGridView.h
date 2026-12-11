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
- (NSImage *)albumGridView:(SLAlbumGridView *)view imageForAlbumAtIndex:(NSUInteger)index;
@optional
- (void)albumGridView:(SLAlbumGridView *)view didSelectAlbumAtIndex:(NSUInteger)index;
/// Double click or Return: play the album.
- (void)albumGridView:(SLAlbumGridView *)view playAlbumAtIndex:(NSUInteger)index;
@end

/**
 * The albums as a grid of covers with title and artist beneath, filling
 * the width of the scroll view it sits in.
 */
@interface SLAlbumGridView : NSView
@property (nonatomic, weak) id<SLAlbumGridViewDelegate> delegate;
/// SLAlbum objects.
@property (nonatomic, copy) NSArray *albums;
@property (nonatomic, assign) NSUInteger selectedIndex;
@property (nonatomic, copy) NSString *emptyMessage;
- (void)scrollSelectionToVisible;
@end

#endif /* SLAlbumGridView_h */
