/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The picture of a folder: every file a soft tile, as big as the space
 * it takes, colored by its kind.
 */

#import <AppKit/AppKit.h>
#import "STScanModel.h"

@class STTreemapView;

@protocol STTreemapViewDelegate <NSObject>
/// The pointer is over a file or folder, or left the picture (nil).
- (void)treemapView:(STTreemapView *)view hoversOver:(STItem *)item;
/// The pointer is over the small items of "folder", drawn together.
- (void)treemapView:(STTreemapView *)view hoversOverSmallItems:(NSUInteger)count
               size:(uint64_t)size
           inFolder:(uint32_t)folder;
/// A click selected the file or folder under the pointer, at any depth.
- (void)treemapView:(STTreemapView *)view selectsNode:(uint32_t)node;
/// A click selected the small items of "folder", drawn together; they are
/// no one item, so nothing is selected that could be acted on.
- (void)treemapView:(STTreemapView *)view selectsSmallItemsInFolder:(uint32_t)folder;
/// A double click on a file or folder, or on the small items of "node".
- (void)treemapView:(STTreemapView *)view opensNode:(uint32_t)node;
@end

@interface STTreemapView : NSView

@property (nonatomic, weak) id<STTreemapViewDelegate> delegate;
@property (nonatomic, strong) STScanModel *model;
@property (nonatomic) uint32_t folder;
/// The file or folder outlined as selected, at any depth, or ST_NONE.
/// Setting it ends a selection of small items.
@property (nonatomic) uint32_t selectedNode;

/// Lays the picture out again (the tree changed).
- (void)reload;

@end
