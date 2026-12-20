/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuStatusItemsBar.h"
#import "MenuBarLayout.h"

const CGFloat MenuStatusItemsEdgeMargin = 8.0;

/* The titles' overflow item is sized like a short title rather than
   measured, so the decision does not depend on its own outcome. */
static const CGFloat MenuTitleOverflowWidth = 28.0;

@implementation MenuStatusItemsBar
{
    __weak NSView *_barView;
}

- (instancetype)initWithBarView:(NSView *)barView
{
    self = [super init];
    if (self) {
        _barView = barView;
    }
    return self;
}

- (void)setTrailingView:(NSView<MBBarTrailingView> *)view
{
    [_trailingView removeFromSuperview];
    _trailingView = view;
    if (view != nil) {
        [_barView addSubview:view];
    }
    [self layoutTrailingView];
}

- (void)layoutTrailingView
{
    NSView *barView = _barView;
    if (barView == nil) {
        return;
    }
    CGFloat barWidth = NSWidth([barView bounds]);
    CGFloat barHeight = NSHeight([barView bounds]);
    NSArray *titleWidths = [_titles topLevelItemWidths] ?: @[];
    _trailingWidth = _trailingView == nil ? 0.0
        : MAX(0.0, [_trailingView trailingWidthForBarWidth:barWidth titleWidths:titleWidths]);
    [_trailingView setFrame:NSMakeRect(barWidth - MenuStatusItemsEdgeMargin - _trailingWidth, 0,
                                       _trailingWidth, barHeight)];
    if (_titles != nil) {
        NSUInteger visible = [titleWidths count];
        NSUInteger unused = 0;
        [MenuBarLayout layoutForBarWidth:barWidth - _trailingWidth
                              edgeMargin:MenuStatusItemsEdgeMargin
                             titleWidths:titleWidths
                      titleOverflowWidth:MenuTitleOverflowWidth
                             extraWidths:@[]
                      extraOverflowWidth:MenuTitleOverflowWidth
                       visibleTitleCount:&visible
                     collapsedExtraCount:&unused];
        [_titles setVisibleTopLevelItemCount:visible];
        [_titles setFrame:NSMakeRect(0, 0,
                                     MAX(0.0, barWidth - _trailingWidth - MenuStatusItemsEdgeMargin),
                                     barHeight)];
    }
    [barView setNeedsDisplay:YES];
}

@end
