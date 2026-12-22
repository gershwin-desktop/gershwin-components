/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The titles and the clock on the bar draw only their items, never a menu
   background of their own: the bar's background view paints that once
   for the whole bar, and a second pass over one view's frame shows as a
   strip of another shade wherever it differs from the bar's.  Needs a
   display: skips without $DISPLAY, run under xvfb-run. */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>
#import "Testing.h"
#import "MenuBarItemsDrawing.h"
#import "GSTestPlainTheme.h"

/* Counts the menu background passes and the items drawn. */
@interface CountingTheme : GSTheme
{
@public
  NSUInteger backgrounds;
  NSUInteger items;
}
@end

@implementation CountingTheme
- (void)drawMenuRect:(NSRect)rect
              inView:(NSView *)view
        isHorizontal:(BOOL)horizontal
           itemCells:(NSArray *)itemCells
{
  backgrounds++;
  [super drawMenuRect:rect inView:view isHorizontal:horizontal itemCells:itemCells];
}

- (void)drawBorderAndBackgroundForMenuItemCell:(NSMenuItemCell *)cell
                                     withFrame:(NSRect)cellFrame
                                        inView:(NSView *)controlView
                                         state:(GSThemeControlState)state
                                  isHorizontal:(BOOL)isHorizontal
{
  items++;
}
@end

/* A bar view as the titles' and the clock's are. */
@interface BarTitlesView : NSMenuView
@end

@implementation BarTitlesView
- (void)drawRect:(NSRect)dirtyRect
{
  MenuBarDrawItems(self, dirtyRect);
}
@end

static NSMenu *ThreeTitles(void)
{
  NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Bar titles drawing"] autorelease];
  [menu addItemWithTitle:@"File" action:NULL keyEquivalent:@""];
  [menu addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""];
  [menu addItemWithTitle:@"View" action:NULL keyEquivalent:@""];
  return menu;
}

static NSMenuView *Titles(Class class, NSWindow *window)
{
  NSMenuView *view = [[[class alloc] initWithFrame:NSMakeRect(0, 0, 400, 22)] autorelease];
  [view setHorizontal:YES];
  [view setMenu:ThreeTitles()];
  [[window contentView] addSubview:view];
  return view;
}

int main(void)
{
  NSAutoreleasePool *arp = [[NSAutoreleasePool alloc] init];

  START_SET("MenuBarItemsDrawing")
  if (getenv("DISPLAY") == NULL)
    SKIP("no DISPLAY: the bar is a real window, run under xvfb-run")
  GSTestUsePlainTheme();
  [NSApplication sharedApplication];
  CountingTheme *theme = [[CountingTheme alloc] initWithBundle:nil];
  [GSTheme setTheme:theme];

  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 600, 400, 22)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window orderFront:nil];

  NSMenuView *plain = Titles([NSMenuView class], window);
  theme->backgrounds = 0;
  theme->items = 0;
  [plain display];
  PASS(theme->backgrounds == 1,
       "a plain menu view has the theme paint a background of its own");

  [plain removeFromSuperview];
  NSMenuView *titles = Titles([BarTitlesView class], window);
  theme->backgrounds = 0;
  theme->items = 0;
  [titles display];
  PASS(theme->backgrounds == 0, "the bar's titles paint no background of their own");
  PASS(theme->items == 3, "but draw every title");

  theme->items = 0;
  [titles displayRect:[titles rectOfItemAtIndex:1]];
  PASS(theme->backgrounds == 0 && theme->items >= 1 && theme->items < 3,
       "a title repainting itself draws only what was asked, without background");

  [[titles menu] addItemWithTitle:@"Window" action:NULL keyEquivalent:@""];
  theme->items = 0;
  [titles display];
  PASS(theme->items == 4, "a title added since is drawn in its place");

  [window close];
  END_SET("MenuBarItemsDrawing")

  [arp release];
  return 0;
}
