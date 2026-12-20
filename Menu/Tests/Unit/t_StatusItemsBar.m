/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The old Menu shows the status items through the host MenuNext shows them
   with (PLAN.md "Status items" part 2): MenuStatusItemsBar puts the host's
   strip at the bar's right end and lays strip and titles out together.
   Checked with a stand-in strip (where it goes, the room the titles get,
   titles folding only when the strip has folded all it can) and with the
   real host on libStatusBar: an item made through
   [NSStatusBar systemStatusBar] shows at the bar's right end with its
   menu, a change of its length lays the bar out again, a hidden item
   leaves, and the inspector reports the items as MenuNext's does.

   Needs a display (NSMenuView lays out with real fonts): skipped without
   $DISPLAY, run it under xvfb-run. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "../../MenuStatusItemsBar.h"
#import "MBStatusItemsHost.h"
#import "StatusBarHost.h"

/* Stands in for the host's strip: as wide as asked, and it remembers what
   it was told about the titles. */
@interface StubStrip : NSView <MBBarTrailingView>
{
@public
  CGFloat width;
  CGFloat askedBarWidth;
  NSArray *askedTitles;
}
@end

@implementation StubStrip
- (CGFloat)trailingWidthForBarWidth:(CGFloat)barWidth titleWidths:(NSArray *)titleWidths
{
  askedBarWidth = barWidth;
  [askedTitles release];
  askedTitles = [titleWidths copy];
  return width;
}
- (void)dealloc
{
  [askedTitles release];
  [super dealloc];
}
@end

/* Stands in for AppMenuWidget. */
@interface StubTitles : NSView <MenuStatusItemsTitles>
{
@public
  NSArray *widths;
  NSUInteger visible;
}
@end

@implementation StubTitles
- (NSArray *)topLevelItemWidths
{
  return widths;
}
- (void)setVisibleTopLevelItemCount:(NSUInteger)count
{
  visible = count;
}
@end

static NSMenuView *StripMenuView(MBStatusItemsHost *host)
{
  for (NSView *view in [[host strip] subviews])
    {
      if ([view isKindOfClass:[NSMenuView class]])
        {
          return (NSMenuView *)view;
        }
    }
  return nil;
}

static NSMenuItem *EntryFor(MBStatusItemsHost *host, NSStatusItem *item)
{
  for (NSMenuItem *entry in [[StripMenuView(host) menu] itemArray])
    {
      if ([entry representedObject] == item)
        {
          return entry;
        }
    }
  return nil;
}

static void Spin(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

int main(void)
{
  NSAutoreleasePool *arp = [[NSAutoreleasePool alloc] init];
  START_SET("status items on the old Menu's bar")
  if (getenv("DISPLAY") == NULL)
    SKIP("no DISPLAY: NSMenuView needs fonts, run under xvfb-run")
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];

  NSView *barView = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1000, 22)] autorelease];
  StubTitles *titles = [[[StubTitles alloc] initWithFrame:NSZeroRect] autorelease];
  titles->widths = [NSArray arrayWithObjects:@100, @60, @60, nil];
  MenuStatusItemsBar *bar = [[[MenuStatusItemsBar alloc] initWithBarView:barView] autorelease];
  bar.titles = titles;

  /* A stand-in strip. */
  StubStrip *strip = [[[StubStrip alloc] initWithFrame:NSZeroRect] autorelease];
  strip->width = 200;
  [bar setTrailingView:strip];
  PASS([strip superview] == barView, "the strip goes into the bar view");
  PASS(strip->askedBarWidth == 1000 && [strip->askedTitles isEqual:titles->widths],
       "it is asked for its width knowing the bar's and the titles' widths");
  PASS(NSEqualRects([strip frame], NSMakeRect(1000 - MenuStatusItemsEdgeMargin - 200, 0, 200, 22)),
       "it ends a margin short of the bar's right end, at the bar's height");
  PASS(NSWidth([titles frame]) == 1000 - 200 - MenuStatusItemsEdgeMargin,
       "the titles get the rest of the bar");
  PASS(titles->visible == 3, "where all of them fit");
  PASS([bar trailingWidth] == 200, "the strip's width is kept");

  strip->width = 800;
  [bar layoutTrailingView];
  /* 192 left: 100 + 60 and the overflow item fit, the third title not. */
  PASS(titles->visible == 2,
       "with too little room left the titles fold behind their overflow item");
  [barView setFrame:NSMakeRect(0, 0, 1200, 22)];
  [bar layoutTrailingView];
  PASS(titles->visible == 3 && NSMaxX([strip frame]) == 1200 - MenuStatusItemsEdgeMargin,
       "a wider bar: everything fits again and the strip moves to its end");
  [bar setTrailingView:nil];
  PASS([strip superview] == nil && [bar trailingWidth] == 0,
       "taken away, the strip leaves the bar and takes no room");
  PASS(NSWidth([titles frame]) == 1200 - MenuStatusItemsEdgeMargin, "and the titles have it all");
  [barView setFrame:NSMakeRect(0, 0, 1000, 22)];

  /* The real host, as MenuController makes it. */
  MBStatusItemsHost *host = [[MBStatusItemsHost alloc] initWithBar:(MBBarController *)bar];
  PASS([bar trailingView] == [host strip] && [[host strip] superview] == barView,
       "the host's strip is put on the bar");
  NSStatusItem *item = [[NSStatusBar systemStatusBar] statusItemWithLength:60.0];
  [item setAutosaveName:@"org.example.statusitem.alpha"];
  [[item button] setTitle:@"Alpha"];
  NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Alpha"] autorelease];
  [menu addItemWithTitle:@"One" action:NULL keyEquivalent:@""];
  [item setMenu:menu];
  Spin();
  NSMenuItem *entry = EntryFor(host, item);
  PASS(entry != nil && [[entry title] isEqualToString:@"Alpha"],
       "an item of [NSStatusBar systemStatusBar] shows on the bar");
  PASS([entry submenu] == menu, "with its menu as its dropdown");
  NSRect stripFrame = [[host strip] frame];
  PASS(fabs(NSMaxX(stripFrame) - (1000 - MenuStatusItemsEdgeMargin)) < 0.5
       && fabs(NSWidth(stripFrame) - [bar trailingWidth]) < 0.5 && NSWidth(stripFrame) >= 60.0,
       "at the bar's right end, as wide as it needs");
  PASS(fabs(NSWidth([titles frame]) - (1000 - NSWidth(stripFrame) - MenuStatusItemsEdgeMargin)) < 0.5,
       "and the titles end where it begins");

  CGFloat before = [bar trailingWidth];
  [item setLength:120.0];
  Spin();
  PASS(fabs([bar trailingWidth] - (before + 60.0)) < 0.5,
       "a longer item lays the bar out again by itself");
  PASS(NSWidth([titles frame]) < 1000 - before - MenuStatusItemsEdgeMargin,
       "and the titles give it the room");

  [item setVisible:NO];
  Spin();
  PASS(EntryFor(host, item) == nil && [bar trailingWidth] == 0,
       "a hidden item leaves the bar");
  NSArray *report = [host inspectorItems];
  PASS([report count] == 1
       && [[[report objectAtIndex:0] objectForKey:@"identifier"]
              isEqualToString:@"org.example.statusitem.alpha"]
       && [[[report objectAtIndex:0] objectForKey:@"hidden"] boolValue],
       "the inspector reports it by its saved name, hidden");
  [item setVisible:YES];
  Spin();
  PASS(EntryFor(host, item) != nil, "shown again it is back");

  [[NSStatusBar systemStatusBar] removeStatusItem:item];
  Spin();
  PASS([bar trailingWidth] == 0, "a removed item leaves the bar");
  [host release];
  [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
  END_SET("status items on the old Menu's bar")
  [arp release];
  return 0;
}
