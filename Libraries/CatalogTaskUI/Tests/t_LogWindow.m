/* t_LogWindow.m - ObjectTesting coverage for the log window: the title its
   application gives it, and the text it collects.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "BWLogWindowController.h"

static NSTextView *logView(NSWindow *window)
{
  for (NSView *view in [[window contentView] subviews])
    {
      if ([view isKindOfClass: [NSScrollView class]])
        {
          return [(NSScrollView *)view documentView];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [NSApplication sharedApplication];

  START_SET("log window")
    BWLogWindowController *log = [[BWLogWindowController alloc] initWithTitle: @"Installation Log"];
    NSWindow *window = [log window];
    PASS_EQUAL([window title], @"Installation Log", "the application names the window")
    [log appendLog: @"first line\n"];
    [log appendLog: nil];
    [log appendLog: @"second line\n"];
    PASS_EQUAL([logView(window) string], @"first line\nsecond line\n", "texts are added at the end")
    [log clearLog];
    PASS_EQUAL([logView(window) string], @"", "the log can be emptied")
    [window orderFront: nil];
    [window close];
    [log appendLog: @"after closing\n"];
    PASS_EQUAL([logView(window) string], @"after closing\n", "a closed window goes on collecting")
    [log release];
    PASS(YES, "the controller and its window can be released")
  END_SET("log window")

  [pool release];
  return 0;
}
