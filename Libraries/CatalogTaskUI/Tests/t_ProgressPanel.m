/* t_ProgressPanel.m - ObjectTesting coverage for the progress window: its
   place, what closing means, and the view below its row.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWProgressPanel.h"

static NSString * const frameName = @"TestProgressPanel";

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

static BWProgressPanel *newPanel(StopCounter *counter)
{
  return [[BWProgressPanel alloc] initWithRowDelegate: counter autosaveName: frameName];
}

static NSEvent *escapeFor(NSWindow *window)
{
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [window windowNumber] context: nil characters: @"\e"
       charactersIgnoringModifiers: @"\e" isARepeat: NO keyCode: 0];
}

static NSRect placeOf(NSView *view)
{
  return [view convertRect: [view bounds] toView: nil];
}

static CGFloat contentHeight(NSWindow *window)
{
  return NSHeight([[window contentView] frame]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSSize size;
  NSRect screen;
  StopCounter *counter;

  [NSApplication sharedApplication];
  [NSWindow removeFrameUsingName: frameName];
  size = [BWProgressRow preferredSize];
  screen = [[NSScreen mainScreen] frame];
  counter = [[StopCounter new] autorelease];

  START_SET("one panel")
    BWProgressPanel *panel = newPanel(counter);
    PASS_EQUAL([panel title], @"Progress", "the title")
    PASS(fabs(NSMidX([panel frame]) - NSMidX(screen)) <= 1.0 && NSMaxY([panel frame]) == NSMaxY(screen) - 36.0,
         "near the top of the screen")
    PASS(NSEqualSizes([[panel contentView] frame].size, size), "as big as one row")
    PASS([[panel backgroundColor] isEqual: [NSColor windowBackgroundColor]], "the background of a window")
    PASS(![panel isFloatingPanel] && ![panel hidesOnDeactivate] && [panel becomesKeyOnlyIfNeeded],
         "stays when the application is deactivated, takes the key only if needed")
    [panel orderFront: nil];
    [[[panel row] stopButton] performClick: nil];
    PASS(counter->stops == 1, "the stop button asks the delegate")
    [panel sendEvent: escapeFor(panel)];
    PASS(counter->stops == 2 && [panel isVisible], "Escape stops too, and does not close")
    [[panel row] setStopHidden: YES];
    [panel sendEvent: escapeFor(panel)];
    PASS(counter->stops == 2 && [panel isVisible], "but not what cannot be stopped")
    [[panel row] setStopHidden: NO];
    [panel performClose: nil];
    PASS(![panel isVisible] && counter->stops == 2, "closing puts it away and stops nothing")
    [panel orderFront: nil];
    PASS([panel isVisible], "and it can come back")
    [panel close];
    [panel release];
  END_SET("one panel")

  START_SET("a view below the row")
    BWProgressPanel *panel = newPanel(counter);
    CGFloat top = NSMaxY([panel frame]);
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 29)] autorelease];
    [panel setAccessoryView: view];
    PASS(contentHeight(panel) == size.height + 29 && NSMaxY([panel frame]) == top, "the window grows downwards")
    PASS(NSMinY(placeOf([panel row])) == 29 && NSHeight([[panel row] frame]) == size.height,
         "the row keeps its size above the view")
    PASS(NSEqualRects([view frame], NSMakeRect(0, 0, size.width, 29)), "the view is as wide as the row")
    [panel setFrameTopLeftPoint: NSMakePoint(100, 500)];
    top = NSMaxY([panel frame]);
    [panel setAccessoryView: nil];
    PASS(contentHeight(panel) == size.height && NSMaxY([panel frame]) == top && [view superview] == nil,
         "without the view it is as before")
    [panel release];
    panel = newPanel(counter);
    PASS(contentHeight(panel) == size.height && NSMaxY([panel frame]) == top,
         "a move while the view was there is kept")
    [panel release];
    [NSWindow removeFrameUsingName: frameName];
  END_SET("a view below the row")

  START_SET("several rows")
    BWProgressPanel *panel = newPanel(counter);
    CGFloat top = NSMaxY([panel frame]);
    NSMutableArray *rows = [NSMutableArray array];
    for (int i = 0; i < 5; i++) {
      [rows addObject: [[[BWProgressRow alloc] initWithFrame:
          NSMakeRect(0, 0, size.width, size.height)] autorelease]];
    }
    [panel setRows: [rows subarrayWithRange: NSMakeRange(0, 2)]];
    PASS([panel row] == [rows objectAtIndex: 0] && [[panel rows] count] == 2, "the rows are those given")
    PASS(contentHeight(panel) == 2 * size.height + 1 && NSMaxY([panel frame]) == top,
         "a point is between two rows, and the top edge stays")
    PASS(NSMinY(placeOf([rows objectAtIndex: 0])) == size.height + 1 && NSMinY(placeOf([rows objectAtIndex: 1])) == 0,
         "the first is at the top")
    [panel setRows: [rows subarrayWithRange: NSMakeRange(0, 4)]];
    PASS(contentHeight(panel) == 4 * size.height + 3 && NSWidth([[panel contentView] frame]) == size.width,
         "four are shown whole")
    [panel setRows: rows];
    PASS(contentHeight(panel) == 4 * size.height + 3 && NSWidth([[panel contentView] frame]) > size.width
             && NSWidth([[rows lastObject] frame]) == size.width,
         "a fifth brings a scroller beside the rows")
    [panel setFrameTopLeftPoint: NSMakePoint(100, 500)];
    [panel release];
    panel = newPanel(counter);
    PASS(NSMinX([panel frame]) == 100 && NSMaxY([panel frame]) == 500 && contentHeight(panel) == size.height,
         "the upper edge is what is kept")
    [panel release];
    [NSWindow removeFrameUsingName: frameName];
  END_SET("several rows")

  START_SET("several panels")
    BWProgressPanel *first = newPanel(counter);
    [first orderFront: nil];
    BWProgressPanel *second = newPanel(counter);
    [second orderFront: nil];
    BWProgressPanel *third = newPanel(counter);
    PASS(NSMaxY([second frame]) < NSMinY([first frame]) && NSMaxY([third frame]) < NSMinY([second frame]),
         "each below the one before")
    [first setAccessoryView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 29)] autorelease]];
    PASS(!NSIntersectsRect([first frame], [second frame]), "there is room for one to grow")
    [first close];
    [first setAccessoryView: nil];
    BWProgressPanel *fourth = newPanel(counter);
    PASS(NSMaxY([fourth frame]) == NSMaxY(screen) - 36.0, "a closed one takes no place")
    [second close];
    [first release];
    [second release];
    [third release];
    [fourth release];
    [NSWindow removeFrameUsingName: frameName];
  END_SET("several panels")

  [pool release];
  return 0;
}
