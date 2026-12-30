/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the controls write, on a home folder of the test's own. */

#import "RewindPane.h"
#import "RewindSchedule.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSString *Home;

@interface TestPane : RewindPane
@end

@implementation TestPane
- (NSString *)homeFolder
{
  return Home;
}
@end

static RewindSchedule *Written(void)
{
  return [[RewindSchedule alloc] initWithHome:Home];
}

static NSControl *ControlTitled(NSView *view, NSString *title)
{
  for (NSView *each in [view subviews]) {
    if ([each isKindOfClass:[NSButton class]] && [[(NSButton *)each title] isEqual:title]) {
      return (NSControl *)each;
    }
  }
  return nil;
}

int main(void)
{
  @autoreleasepool {
    START_SET("the Rewind pane")
    if ([[[NSProcessInfo processInfo] environment] objectForKey:@"DISPLAY"] == nil) {
      SKIP("no display")
    }
    [NSApplication sharedApplication];
    Home = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSBundle *bundle = [NSBundle bundleWithPath:[[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent:@"../../Rewind.prefPane"]];
    if (bundle == nil) {
      SKIP("the pane is not built")
    }
    TestPane *pane = [[TestPane alloc] initWithBundle:bundle];
    NSView *view = [pane loadMainView];
    NSButton *enabled = (NSButton *)ControlTitled(view, @"Take snapshots of my home folder");
    NSButton *thin = (NSButton *)ControlTitled(view, @"After two days, keep one snapshot a day");
    NSControl *now = ControlTitled(view, @"Snapshot Now");
    NSMutableArray *popUps = [NSMutableArray array];
    NSTextField *time = nil;
    for (NSView *each in [view subviews]) {
      if ([each isKindOfClass:[NSPopUpButton class]]) {
        [popUps addObject:each];
      }
      else if ([each isKindOfClass:[NSTextField class]] && [(NSTextField *)each isEditable]) {
        time = (NSTextField *)each;
      }
      PASS(NSContainsRect([view bounds], [each frame]), "it is inside the pane")
      if ([each isKindOfClass:[NSButton class]] && ![each isKindOfClass:[NSPopUpButton class]]) {
        PASS([[(NSButton *)each cell] cellSize].width <= NSWidth([each frame]),
             "\"%s\" is not cut", [[(NSButton *)each title] UTF8String])
      }
    }
    PASS(time != nil && [popUps count] == 2, "it has its controls")
    PASS([enabled isEnabled] && ![thin isEnabled] && ![now isEnabled] && ![time isEnabled],
         "while snapshots are off only their check box can be used")
    [enabled performClick:nil];
    PASS(Written().enabled, "a click is written at once")
    PASS([thin isEnabled] && [now isEnabled] && ![time isEnabled],
         "and the rest can be used, but hourly snapshots have no time")
    NSPopUpButton *frequency = [popUps firstObject];
    [frequency selectItemAtIndex:2];
    [frequency sendAction:[frequency action] to:[frequency target]];
    PASS([Written().frequency isEqual:@"daily"] && [time isEnabled], "daily ones have")
    [time setStringValue:@" 21:45 "];
    [time sendAction:[time action] to:[time target]];
    PASS_EQUAL(Written().time, @"21:45", "a time is written")
    [time setStringValue:@"9 pm"];
    [time sendAction:[time action] to:[time target]];
    PASS([Written().time isEqual:@"21:45"] && [[time stringValue] isEqual:@"21:45"],
         "anything else leaves the one before")
    [thin performClick:nil];
    PASS(!Written().thin, "a check box that comes ticked can be turned off")
    [(NSButton *)now performClick:nil];
    PASS([[NSFileManager defaultManager]
             fileExistsAtPath:[Home stringByAppendingPathComponent:@"Library/Rewind/SnapshotNow"]],
         "Snapshot Now asks the job")
    [[NSFileManager defaultManager] removeItemAtPath:Home error:NULL];
    END_SET("the Rewind pane")
  }
  return 0;
}
