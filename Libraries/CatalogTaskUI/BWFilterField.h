/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The field editor of a filter field above a list. A single line has nowhere
   to move the text cursor up or down, so these keys leave the field and move
   the selection of the list instead. The window's delegate returns it from
   windowWillReturnFieldEditor:toObject:. */
@interface BWFilterFieldEditor : NSTextView
{
    NSTableView *_filteredTable;
}

/* Not retained. */
@property (nonatomic, assign) NSTableView *filteredTable;

@end

/* An empty filter field: a search field when the theme can draw one, else a
   text field with round ends, which has the same setPlaceholderString:. */
NSTextField *BWFilterField(NSRect frame);
