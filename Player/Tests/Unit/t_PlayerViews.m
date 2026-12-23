/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PlayerViews.m - labels for titles, artists and station names shorten
 * long text in the middle, so both its start and its end stay readable.
 * NSTextField needs NSApp, so this test needs an X display (DISPLAY). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "PlayerViews.h"
#import "GSTestPlainTheme.h"

/* Five rows of text for a table */
@interface FiveRows : NSObject
@end

@implementation FiveRows
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return [t tag] > 0 ? [t tag] : 5; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
  return [NSString stringWithFormat: @"Row %ld", (long)row];
}
@end

static NSEvent *rightClickAt(NSView *view, NSPoint point)
{
  NSPoint inWindow = [view convertPoint: point toView: nil];
  return [NSEvent mouseEventWithType: NSRightMouseDown location: inWindow modifierFlags: 0
                           timestamp: 0 windowNumber: [[view window] windowNumber]
                             context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  START_SET("labels")
    NSTextField *label = PlayerMakeLabel([NSFont systemFontOfSize: 11]);
    PASS([[label cell] lineBreakMode] == NSLineBreakByTruncatingMiddle,
         "long text is shortened in the middle");
    PASS(![[label cell] wraps], "on a single line");
    PASS(![label isEditable] && ![label isSelectable] && ![label isBezeled]
         && ![label drawsBackground], "it is a plain label");

    PASS([label isKindOfClass: [NSTextField class]] && [label class] == [NSTextField class],
         "a plain NSTextField, so tools see a text field");
  END_SET("labels")

  START_SET("window with a curved bottom")
    /* _WM_SHAPE_PATH: version, then commands; a point is four 16.16
     * numbers: fraction of the width, pixels, fraction of the height, pixels */
#define F(x) ((int32_t)lround((x) * 65536.0))
    NSData *path = PlayerBottomCurveShapePath(8, 10);
    const int32_t *v = [path bytes];
    PASS([path length] == 56 * sizeof(int32_t), "one outline, 56 values");
    PASS(v[0] == 1, "in the first version of the format");
    PASS(v[1] == 0 && v[2] == 0 && v[3] == 0 && v[4] == 0 && v[5] == 0,
         "starting at the top left corner");
    PASS(v[6] == 1 && v[7] == F(1) && v[9] == 0,
         "along the top to the top right corner");
    PASS(v[11] == 1 && v[12] == F(1) && v[14] == F(1) && v[15] == F(-18),
         "down the right side to where the rounded corner starts");
    PASS(v[16] == 2 && v[25] == F(1) && v[26] == F(-10) && v[27] == F(1) && v[28] == F(-8),
         "a quarter circle of 10 pixels into the bottom edge, 8 pixels up");
    PASS(v[29] == 2 && v[30] == F(2.0 / 3) && v[31] == F(-10.0 / 3)
         && v[32] == F(1) && v[33] == F(8.0 / 3),
         "the bottom curves down, so it touches the bottom in the middle");
    PASS(v[38] == 0 && v[39] == F(10) && v[40] == F(1) && v[41] == F(-8),
         "to where the left corner starts");
    PASS(v[42] == 2 && v[51] == 0 && v[52] == 0 && v[53] == F(1) && v[54] == F(-18),
         "a quarter circle up to the left side");
    PASS(v[55] == 3, "and closed");
  END_SET("window with a curved bottom")

  START_SET("a table's context menu acts on the row clicked")
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: YES];
    PlayerContextTableView *table = [[[PlayerContextTableView alloc]
      initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"text"] autorelease];
    [column setWidth: 280];
    [table addTableColumn: column];
    FiveRows *rows = [[FiveRows new] autorelease];
    [table setDataSource: rows];
    [table setRowHeight: 20];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    [menu addItemWithTitle: @"Remove Bookmark" action: NULL keyEquivalent: @""];
    [table setMenu: menu];
    [[window contentView] addSubview: table];
    [table reloadData];
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];

    NSRect third = [table rectOfRow: 2];
    NSMenu *shown = [table menuForEvent: rightClickAt(table, NSMakePoint(NSMidX(third), NSMidY(third)))];
    PASS(shown == menu && [table menuRow] == 2, "a right-click on a row is on that row");
    PASS([table selectedRow] == 2, "which is chosen, so it is seen what the menu acts on");
    [table deselectAll: nil];
    NSRect fifth = [table rectOfRow: 4];
    shown = [table menuForEvent: rightClickAt(table, NSMakePoint(NSMidX(fifth), NSMidY(fifth)))];
    PASS(shown == menu && [table menuRow] == 4, "also with nothing chosen before");
    NSPoint below = NSMakePoint(10, [table isFlipped] ? NSMaxY(fifth) + 30 : NSMinY(fifth) - 30);
    shown = [table menuForEvent: rightClickAt(table, below)];
    PASS(shown == nil && [table menuRow] == -1, "below the rows there is no menu");
    [window release];
  END_SET("a table's context menu acts on the row clicked")

  START_SET("a row is scrolled fully into view")
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: YES];
    PlayerContextTableView *table = [[[PlayerContextTableView alloc]
      initWithFrame: NSZeroRect] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"text"] autorelease];
    [column setWidth: 200];
    [table addTableColumn: column];
    [table setTag: 12];
    FiveRows *rows = [[FiveRows new] autorelease];
    [table setDataSource: rows];
    [table setRowHeight: 20];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSZeroRect] autorelease];
    [scroll setDocumentView: table];
    [scroll setHasVerticalScroller: YES];
    [[window contentView] addSubview: scroll];
    [table reloadData];
    /* Asked before the list has its size, as when a book is shown */
    [table showRowFully: 0];
    [scroll setFrame: NSMakeRect(0, 0, 250, 200)];
    NSRect visible = [table visibleRect];
    PASS(NSContainsRect(visible, [table rectOfRow: 0]),
         "a row asked for before the list has its size is all in view once it has");
    [table showRowFully: 11];
    visible = [table visibleRect];
    PASS(NSContainsRect(visible, [table rectOfRow: 11]), "so is the last");
    [table showRowFully: 5];
    PASS(NSEqualRects(visible, [table visibleRect]), "a row in view already does not scroll");
    /* Scrolled down a little, so the first row is partly hidden */
    NSClipView *clip = [scroll contentView];
    [clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint(0, NSMinY([table rectOfRow: 0]) + 6)]];
    [scroll reflectScrolledClipView: clip];
    PASS(!NSContainsRect([table visibleRect], [table rectOfRow: 0]), "a row partly in view");
    [table showRowFully: 0];
    PASS(NSContainsRect([table visibleRect], [table rectOfRow: 0]), "is scrolled fully into view");
    [window release];
  END_SET("a row is scrolled fully into view")


  START_SET("a subwindow never has no size")
    NSRect parked = PlayerSubwindowFrame(NSZeroRect, NO);
    PASS(NSWidth(parked) >= 1 && NSHeight(parked) >= 1, "a view of no size gets a pixel");
    PASS(NSMaxX(parked) <= 0 && NSMaxY(parked) <= 0, "outside the window");
    PASS(NSEqualRects(PlayerSubwindowFrame(NSMakeRect(10, 20, 0, 50), NO), parked),
         "so does one of no width");
    PASS(NSEqualRects(PlayerSubwindowFrame(NSMakeRect(0, 0, 300, 200), YES), parked),
         "and a hidden one");
    PASS(NSEqualRects(PlayerSubwindowFrame(NSMakeRect(0, 40, 300, 200), NO), NSMakeRect(0, 40, 300, 200)),
         "a view shown has its frame");
  END_SET("a subwindow never has no size")

  START_SET("a progress bar on a selected row")
    /* The selection's color is the bar's own; a theme draws the text of
     * a selected row in a color of its own, here yellow on blue */
    PlayerProgressCell *cell = [[[PlayerProgressCell alloc] initTextCell: @"2 h left"] autorelease];
    [cell setProgress: 1.0];
    [cell setOnSelection: YES];
    [cell setTextColor: [NSColor colorWithCalibratedRed: 1 green: 1 blue: 0 alpha: 1]];
    NSRect frame = NSMakeRect(0, 0, 150, 44);
    NSView *plain = [[[NSView alloc] initWithFrame: frame] autorelease];
    NSImage *image = [[[NSImage alloc] initWithSize: frame.size] autorelease];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed: 0.23 green: 0.47 blue: 0.85 alpha: 1] set];
    NSRectFill(frame);
    [cell drawInteriorWithFrame: frame inView: plain];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: frame] autorelease];
    [image unlockFocus];
    NSRect bar = [cell barRectForFrame: frame flipped: NO];
    /* Bitmap rows count from the top */
    NSColor *drawn = [[rep colorAtX: (NSInteger)NSMidX(bar) y: 44 - 1 - (NSInteger)NSMinY(bar)]
      colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    PASS([drawn redComponent] > 0.9 && [drawn greenComponent] > 0.9 && [drawn blueComponent] < 0.1,
         "the bar on a selected row is drawn in the color of its text (%.2f %.2f %.2f)",
         [drawn redComponent], [drawn greenComponent], [drawn blueComponent]);
  END_SET("a progress bar on a selected row")

  START_SET("the volume row shows its words whole")
    /* German says Volume and Mute in longer words than English */
    NSTextField *label = PlayerMakeLabel([NSFont systemFontOfSize: 11]);
    [label setStringValue: @"Lautst\u00e4rke:"];
    [label setAlignment: NSRightTextAlignment];
    NSSlider *slider = [[[NSSlider alloc] initWithFrame: NSZeroRect] autorelease];
    NSButton *mute = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
    [mute setButtonType: NSSwitchButton];
    [mute setTitle: @"Ton aus"];
    [[mute cell] setControlSize: NSSmallControlSize];
    [mute setFont: [NSFont systemFontOfSize: 11]];
    PlayerLayoutVolumeRow(label, slider, mute, 120, 260, 40);
    PASS(NSWidth([label frame]) >= [[label cell] cellSize].width,
         "the label has room for its text (%.0f for %.0f)",
         NSWidth([label frame]), [[label cell] cellSize].width);
    PASS(NSWidth([mute frame]) >= [[mute cell] cellSize].width,
         "Mute has room for its title (%.0f for %.0f)",
         NSWidth([mute frame]), [[mute cell] cellSize].width);
    PASS(NSMaxX([label frame]) < NSMinX([slider frame]) && NSMaxX([slider frame]) < NSMinX([mute frame]),
         "label, slider and Mute stand side by side");
    PASS(fabs((NSMinX([label frame]) + NSMaxX([mute frame])) / 2 - 260) <= 1,
         "the group stays centered");
  END_SET("the volume row shows its words whole")

  [arp release];
  return 0;
}
