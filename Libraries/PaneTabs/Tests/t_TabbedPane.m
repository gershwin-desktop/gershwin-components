/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A pane of three tabs, the second of which this computer cannot use: the
   other two must work, and a tab may be active only while it is in view. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "TabbedPane.h"

static NSMutableArray *events;

@interface TestTab : NSObject <PaneTab>
{
  NSView *_view;
}
@end

@implementation TestTab

+ (NSString *)tabTitle { return NSStringFromClass(self); }
+ (BOOL)isCompatible { return YES; }
+ (NSString *)compatibilityReason { return nil; }

- (id)init
{
  if ((self = [super init]))
    {
      [events addObject: [NSString stringWithFormat: @"%@ made", [self class]]];
    }
  return self;
}

- (void)dealloc
{
  [_view release];
  [super dealloc];
}

- (NSView *)createMainView
{
  if (_view == nil)
    {
      _view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    }
  return _view;
}

- (void)tabDidShow
{
  [events addObject: [NSString stringWithFormat: @"%@ shown", [self class]]];
}

- (void)tabDidHide
{
  [events addObject: [NSString stringWithFormat: @"%@ hidden", [self class]]];
}

@end

@interface FirstTab : TestTab
@end
@implementation FirstTab
@end

@interface MissingTab : TestTab
@end
@implementation MissingTab
+ (BOOL)isCompatible { return NO; }
+ (NSString *)compatibilityReason { return @"The test tool is missing"; }
@end

@interface LastTab : TestTab
@end
@implementation LastTab
@end

@interface TestPane : TabbedPane
@end

@implementation TestPane
- (NSArray *)tabClasses
{
  return @[[FirstTab class], [MissingTab class], [LastTab class]];
}
@end

/* The view of the class cls at or below view. */
static id ViewOfClass(NSView *view, Class cls)
{
  if ([view isKindOfClass: cls])
    {
      return view;
    }
  for (NSView *sub in [view subviews])
    {
      id found = ViewOfClass(sub, cls);
      if (found != nil)
        {
          return found;
        }
    }
  return nil;
}

static NSArray *TakeEvents(void)
{
  NSArray *taken = [[events copy] autorelease];
  [events removeAllObjects];
  return taken;
}

static NSBundle *TestBundle(NSString *dir)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [@{@"CFBundleIdentifier": @"org.example.tabbedpane"}
    writeToFile: [dir stringByAppendingPathComponent: @"Info-gnustep.plist"] atomically: YES];
  return [NSBundle bundleWithPath: dir];
}

int main(void)
{
  START_SET("TabbedPane")

  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[[NSProcessInfo processInfo] globallyUniqueString] stringByAppendingPathExtension: @"prefPane"]];
  events = [NSMutableArray new];
  [NSApplication sharedApplication];

  TestPane *pane = [[TestPane alloc] initWithBundle: TestBundle(dir)];
  NSView *view = [pane loadMainView];
  NSTabView *tabs = ViewOfClass(view, [NSTabView class]);

  PASS_EQUAL([[tabs tabViewItems] valueForKey: @"label"],
             (@[@"FirstTab", @"MissingTab", @"LastTab"]), "a tab per class, in order");
  PASS_EQUAL(TakeEvents(), (@[@"FirstTab made", @"LastTab made"]),
             "a tab that cannot be used is not made, and none is active before the pane is chosen");
  PASS([pane loadMainView] == view, "the pane has one view");

  [pane didSelect];
  PASS_EQUAL(TakeEvents(), (@[@"FirstTab shown"]), "choosing the pane shows its first tab");

  [tabs selectTabViewItemAtIndex: 1];
  PASS_EQUAL(TakeEvents(), (@[@"FirstTab hidden"]), "a tab that leaves the view is told");
  NSTextField *reason = ViewOfClass([[tabs selectedTabViewItem] view], [NSTextField class]);
  PASS_EQUAL([reason stringValue], @"The test tool is missing", "the unusable tab says why");

  [tabs selectTabViewItemAtIndex: 2];
  PASS_EQUAL(TakeEvents(), (@[@"LastTab shown"]), "the tab behind it works");

  [pane didUnselect];
  PASS_EQUAL(TakeEvents(), (@[@"LastTab hidden"]), "leaving the pane hides its tab");
  [tabs selectTabViewItemAtIndex: 0];
  PASS_EQUAL(TakeEvents(), (@[]), "no tab is active while the pane is not chosen");
  [pane didSelect];
  PASS_EQUAL(TakeEvents(), (@[@"FirstTab shown"]), "choosing the pane again shows the tab it stands at");

  NSView *content = [[(id<PaneTab>)[[tabs selectedTabViewItem] identifier] createMainView] retain];
  PASS(NSEqualSizes([content frame].size, [tabs contentRect].size), "the content fills the tab");
  [view setFrameSize: NSMakeSize(700, 500)];
  PASS(NSEqualSizes([content frame].size, [tabs contentRect].size), "and follows a new size");
  [content release];

  [pane release];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];

  END_SET("TabbedPane")
  return 0;
}
