/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class SPPane;

@protocol SPGridViewTarget
- (void)gridChosePane:(SPPane *)pane;
@end

/* The overview: one row of icons per category, on alternating bands. */
@interface SPGridView : NSView
{
  NSArray *_panes;
  NSString *_search;
  id <SPGridViewTarget> _target;
}

- (id)initWithWidth:(CGFloat)width
              panes:(NSArray *)panes
             target:(id <SPGridViewTarget>)target;

/* The space of one pane in the grid, and of its name within it. */
+ (NSSize)itemSize;
+ (NSRect)labelRectFlipped:(BOOL)flipped;

/* How far down a row with these names sits to look centered on its band. */
+ (CGFloat)dropForNames:(NSArray *)names;

/* Shows only the panes whose label contains the text.  The height keeps
 * that of the whole grid, so that the window does not jump while typing. */
- (void)setSearch:(NSString *)search;

/* The panes shown, in order. */
- (NSArray *)visiblePanes;

@end
