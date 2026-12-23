/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWFilterField.h"

/* The theme's button that empties the field empties its cell only: the text
   being edited stays, and nobody is told. */
@interface BWFilterSearchField : NSSearchField
@end

@implementation BWFilterSearchField

- (void)mouseDown:(NSEvent *)event
{
    BOOL hadText = [[[self cell] stringValue] length] > 0;
    [super mouseDown:event];
    if (hadText && [[[self cell] stringValue] length] == 0) {
        [[self currentEditor] setString:@""];
        [self sendAction:[self action] to:[self target]];
    }
}

@end

NSTextField *BWFilterField(NSRect frame)
{
    if ([NSSearchFieldCell instancesRespondToSelector:@selector(EAUsearchButtonRectForBounds:)]) {
        return [[[BWFilterSearchField alloc] initWithFrame:frame] autorelease];
    }
    NSTextField *field = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [field setBezeled:YES];
    [field setBezelStyle:NSTextFieldRoundedBezel];
    [field setEditable:YES];
    [field setSelectable:YES];
    return field;
}

@implementation BWFilterFieldEditor

@synthesize filteredTable = _filteredTable;

- (id)initWithFrame:(NSRect)frame textContainer:(NSTextContainer *)container
{
    self = [super initWithFrame:frame textContainer:container];
    if (self != nil) {
        /* The window does this for its own editor only. */
        [self setFieldEditor:YES];
    }
    return self;
}

- (void)leaveForRowAtOffset:(NSInteger)offset
{
    NSInteger count = [_filteredTable numberOfRows];
    if (count == 0) {
        return;
    }
    /* One step from the selected row, not to the first: the first is mostly
       selected already, and the key would seem to do nothing. */
    NSInteger selected = [_filteredTable selectedRow];
    NSInteger row = selected >= 0 ? selected + offset : offset > 0 ? 0 : count - 1;
    row = MAX(0, MIN(row, count - 1));
    [[_filteredTable window] makeFirstResponder:_filteredTable];
    [_filteredTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [_filteredTable scrollRowToVisible:row];
}

- (void)moveUp:(id)sender
{
    [self leaveForRowAtOffset:-1];
}

- (void)moveDown:(id)sender
{
    [self leaveForRowAtOffset:1];
}

@end
