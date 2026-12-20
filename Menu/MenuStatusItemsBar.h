/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBBarController.h"

/* The room between the status items and the bar's right end, the same as
   MenuNext keeps. */
extern const CGFloat MenuStatusItemsEdgeMargin;

/* What the bar's titles (AppMenuWidget) offer the layout. */
@protocol MenuStatusItemsTitles <NSObject>
/* The titles' widths before any folds, left to right. */
- (NSArray<NSNumber *> *)topLevelItemWidths;
/* Shows that many titles, the rest behind an overflow item. */
- (void)setVisibleTopLevelItemCount:(NSUInteger)count;
- (void)setFrame:(NSRect)frame;
@end

/* The bar as the status items host (MBStatusItemsHost, shared with
 * MenuNext) sees it: it puts the host's strip at the bar's right end and
 * lays strip and titles out together whenever either changes.  The strip
 * chooses what it shows knowing how wide the titles are (they keep their
 * room, Q072); the titles get the rest and fold behind their own overflow
 * item only when even that is too little.  Answers the two messages the
 * host sends MBBarController. */
@interface MenuStatusItemsBar : NSObject

- (instancetype)initWithBarView:(NSView *)barView;

@property (nonatomic, weak) id<MenuStatusItemsTitles> titles;

/* The strip at the bar's right end, nil for none. */
@property (nonatomic, strong) NSView<MBBarTrailingView> *trailingView;

/* Lays strip and titles out for the bar view's width now. */
- (void)layoutTrailingView;

/* The strip's width after the last layout. */
@property (nonatomic, readonly) CGFloat trailingWidth;

@end
