/* t_ProgressRow.m - ObjectTesting coverage for the row Build's progress
   window shows: the layout of the file manager's progress window, and a
   stop button that asks the build to stop once.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWProgressRow.h"

@interface StopCounter : NSObject <BWProgressRowDelegate>
{
@public
  int stops;
}
@end

@implementation StopCounter
- (void)progressRowDidRequestStop:(BWProgressRow *)row
{
  stops++;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSSize size;
  BWProgressRow *row;
  StopCounter *counter;
  NSRect bar, stop, title, status, icon;
  NSView *view;
  NSImageView *iconView = nil;
  NSTextField *titleField = nil;
  NSTextField *statusField = nil;

  [NSApplication sharedApplication];

  START_SET("layout")
    size = [BWProgressRow preferredSize];
    PASS(size.width == 460.0, "as wide as the file manager's progress window")
    row = [[[BWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)]
            autorelease];
    PASS([row isFlipped], "rows are laid out from the top")
    for (view in [row subviews]) {
      if ([view isKindOfClass:[NSImageView class]]) {
        iconView = (NSImageView *)view;
      } else if ([view isKindOfClass:[NSTextField class]]) {
        if (titleField == nil) {
          titleField = (NSTextField *)view;
        } else {
          statusField = (NSTextField *)view;
        }
      }
    }
    PASS(iconView != nil && titleField != nil && statusField != nil,
         "an icon, a title and a status line")
    icon = [iconView frame];
    title = [titleField frame];
    status = [statusField frame];
    bar = [[row bar] frame];
    stop = [[row stopButton] frame];
    PASS(NSWidth(icon) == 32.0 && NSMinX(icon) == 24.0, "a 32 point icon at the side margin")
    PASS(NSMinY(icon) == ceil((size.height - 32.0) / 2.0), "the icon is centered vertically")
    PASS(NSMinY(title) == 12.0 && NSMinX(title) == NSMaxX(icon) + 12.0,
         "the title starts beside the icon at the top")
    PASS(NSMinY(bar) == NSMaxY(title) + 4.0 && NSMinX(bar) == NSMinX(title),
         "the bar under the title")
    PASS(NSMinY(status) == NSMaxY(bar) + 4.0, "the status under the bar")
    PASS(NSMaxY(status) + 12.0 == size.height, "the row ends twelve points under the status")
    PASS(NSWidth(stop) == 14.0 && NSMinX(stop) == NSMaxX(bar) + 8.0,
         "a small stop button at the end of the bar")
    PASS(NSMaxX(stop) == size.width - 24.0, "the stop button keeps the side margin")
    PASS(fabs(NSMidY(stop) - NSMidY(bar)) <= 0.5, "the stop button is centered on the bar")
    PASS(NSMaxX(title) == NSMaxX(stop) && NSMaxX(status) == NSMaxX(stop),
         "the lines run to the stop button's edge")
    PASS([[titleField textColor] isEqual:[NSColor controlTextColor]]
             && [[statusField textColor] isEqual:[NSColor controlTextColor]],
         "both lines have the color of text")
    PASS([[titleField font] pointSize] == 12.0 && [[statusField font] pointSize] == 10.0,
         "the title is a little larger than the status")
    PASS(NSHeight(title) == ceil([[titleField font] defaultLineHeightForFont]) + 2.0
             && NSHeight(status) == ceil([[statusField font] defaultLineHeightForFont]) + 2.0,
         "each line is as high as its font needs")
    PASS(![[row stopButton] isBordered] && [[row stopButton] image] != nil,
         "the stop button is an image, not a push button")
  END_SET("layout")

  START_SET("nothing to show progress of")
    row = [[[BWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)]
            autorelease];
    [row setProgressHidden:YES];
    titleField = nil;
    for (view in [row subviews]) {
      if ([view isKindOfClass:[NSTextField class]]) {
        if (titleField == nil) {
          titleField = (NSTextField *)view;
        } else {
          statusField = (NSTextField *)view;
        }
      }
    }
    PASS([[row bar] isHidden] && [[row stopButton] isHidden], "neither a bar nor a stop button")
    PASS(NSMinY([statusField frame]) == NSMaxY([titleField frame]) + 4.0
             && fabs(NSMinY([titleField frame]) + NSMaxY([statusField frame]) - size.height) <= 1.0,
         "the two lines are in the middle")
    [row setProgressHidden:NO];
    PASS(NSEqualRects([titleField frame], title) && NSEqualRects([statusField frame], status)
             && ![[row bar] isHidden] && ![[row stopButton] isHidden],
         "and go back to their places")
    [row setStopHidden:YES];
    PASS(![[row bar] isHidden] && [[row stopButton] isHidden], "work that cannot be stopped has no button")
    [row setProgressHidden:YES];
    [row setProgressHidden:NO];
    PASS([[row stopButton] isHidden], "nor does it get one later")
  END_SET("nothing to show progress of")

  START_SET("texts")
    row = [[[BWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, 460, 80)] autorelease];
    [row setTitle:@"Building TextEdit"];
    [row setStatus:@"12 of 40 files"];
    PASS_EQUAL([row title], @"Building TextEdit", "the title is kept")
    PASS_EQUAL([row status], @"12 of 40 files", "the status is kept")
    [row setStatus:nil];
    PASS_EQUAL([row status], @"", "no status is an empty line")
  END_SET("texts")

  START_SET("bar")
    row = [[[BWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, 460, 80)] autorelease];
    PASS([row isIndeterminate], "a new row does not know how much is left")
    [row setMaxValue:40];
    PASS(![row isIndeterminate] && [row maxValue] == 40 && [row doubleValue] == 0,
         "a maximum makes the bar determinate and empty")
    [row setDoubleValue:12];
    PASS([row doubleValue] == 12, "the value is shown")
    [row setMaxValue:0];
    PASS([row maxValue] == 1, "a bar is never empty of range")
    [row setIndeterminate:YES];
    PASS([row isIndeterminate], "the bar can go back to not knowing")
  END_SET("bar")

  START_SET("stop")
    row = [[[BWProgressRow alloc] initWithFrame:NSMakeRect(0, 0, 460, 80)] autorelease];
    counter = [[StopCounter new] autorelease];
    [row setDelegate:counter];
    PASS([row isStopEnabled], "stopping is possible at first")
    [[row stopButton] performClick:nil];
    PASS(counter->stops == 1, "the stop button asks the delegate")
    [row setStopEnabled:NO];
    [[row stopButton] performClick:nil];
    PASS(counter->stops == 1, "a disabled stop button asks nothing")
  END_SET("stop")

  [pool release];
  return 0;
}
