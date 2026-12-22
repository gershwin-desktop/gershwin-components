/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The picture of a folder: every file a soft tile, as big as the space
 * it takes, coloured by its kind.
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
/// A click selected the item of the shown folder that holds "node".
- (void)treemapView:(STTreemapView *)view selectsTop:(uint32_t)top;
/// A double click: open that item.
- (void)treemapView:(STTreemapView *)view opensTop:(uint32_t)top;
@end

@interface STTreemapView : NSView

@property (nonatomic, weak) id<STTreemapViewDelegate> delegate;
@property (nonatomic, strong) STScanModel *model;
@property (nonatomic) uint32_t folder;
/// The item of the shown folder outlined as selected, or ST_NONE.
@property (nonatomic) uint32_t selectedTop;

/// Lays the picture out again (the tree changed).
- (void)reload;

@end
