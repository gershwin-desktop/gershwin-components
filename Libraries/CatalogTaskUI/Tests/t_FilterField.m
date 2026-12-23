/* t_FilterField.m - ObjectTesting coverage for the filter field: the arrow
   keys leave it and move the selection of the list below.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWFilterField.h"

@interface TestRows : NSObject <NSTableViewDataSource, NSWindowDelegate>
{
  BWFilterFieldEditor *_editor;
  NSInteger _count;
  NSString *_filteredWith;
}
@property (copy) NSString *filteredWith;
@property (assign) BWFilterFieldEditor *editor;
@property (assign) NSInteger count;
@end

@implementation TestRows
@synthesize editor = _editor;
@synthesize count = _count;
@synthesize filteredWith = _filteredWith;
- (void)dealloc
{
  [_filteredWith release];
  [super dealloc];
}
- (void)filter:(id)sender
{
  [self setFilteredWith: [sender stringValue]];
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  return _count;
}
- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  return @"a row";
}
- (id)windowWillReturnFieldEditor:(NSWindow *)sender toObject:(id)object
{
  return [object isKindOfClass: [NSTextField class]] ? _editor : nil;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [NSApplication sharedApplication];

  START_SET("filter field")
    NSRect frame = NSMakeRect(0, 0, 200, 200);
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: frame
                                                    styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    NSTextField *field = BWFilterField(NSMakeRect(0, 170, 200, 22));
    TestRows *rows = [[TestRows new] autorelease];
    BWFilterFieldEditor *editor = [[BWFilterFieldEditor new] autorelease];

    [window setReleasedWhenClosed: NO];
    [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease]];
    [table setDataSource: rows];
    [editor setFilteredTable: table];
    [rows setEditor: editor];
    [window setDelegate: rows];
    [[window contentView] addSubview: table];
    [[window contentView] addSubview: field];

    PASS([field isEditable] && [field respondsToSelector: @selector(setPlaceholderString:)], "the field takes text")

    [window makeFirstResponder: field];
    PASS([window firstResponder] == (id)editor, "the field is edited with this editor")
    PASS([editor isFieldEditor], "which treats Return and Tab as keys that end the editing")
    [editor moveDown: nil];
    PASS([window firstResponder] == (id)editor, "an empty list is not entered")

    [rows setCount: 3];
    [table reloadData];
    [editor moveDown: nil];
    PASS([window firstResponder] == table && [table selectedRow] == 0, "Down selects the first row when none is")
    [window makeFirstResponder: field];
    [editor moveDown: nil];
    PASS([table selectedRow] == 1, "Down goes on from the selected row")
    [window makeFirstResponder: field];
    [editor moveUp: nil];
    PASS([table selectedRow] == 0, "Up goes back")
    [window makeFirstResponder: field];
    [editor moveUp: nil];
    PASS([table selectedRow] == 0, "and stays on the first row")
    [table deselectAll: nil];
    [window makeFirstResponder: field];
    [editor moveUp: nil];
    PASS([table selectedRow] == 2, "Up selects the last row when none is")

    if ([field isKindOfClass: [NSSearchField class]])
      {
        NSRect clear = [(NSSearchFieldCell *)[field cell] cancelButtonRectForBounds: [field bounds]];
        NSPoint middle = [field convertPoint: NSMakePoint(NSMidX(clear), NSMidY(clear)) toView: nil];

        [field setTarget: rows];
        [field setAction: @selector(filter:)];
        [field setStringValue: @"some text"];
        [window makeFirstResponder: field];
        [field mouseDown: [NSEvent mouseEventWithType: NSLeftMouseDown
                                             location: middle
                                        modifierFlags: 0
                                            timestamp: 0
                                         windowNumber: [window windowNumber]
                                              context: nil
                                          eventNumber: 0
                                           clickCount: 1
                                             pressure: 1.0]];
        PASS_EQUAL([rows filteredWith], @"", "the button in the field says that the text is gone")
        PASS_EQUAL([[field currentEditor] string], @"", "also the text being edited")
      }
  END_SET("filter field")

  [pool release];
  return 0;
}
