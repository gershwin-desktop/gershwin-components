/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/NSView.h>

@class NSTableHeaderCell;

/* A title bar for a pane that is not a table, drawn with the theme's table
   header cell so it reads as one row with the column headers beside it. */
@interface PaneHeaderView : NSView
{
  NSTableHeaderCell *cell;
}

- (id)initWithFrame:(NSRect)frame title:(NSString *)title;

@end
