/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PVToolbar.m - the window's toolbar: the items it starts with and may
 * take, that each item carries its control, and that the controls still
 * reach the viewer and show what the viewer tells them. Builds views, so
 * it needs DISPLAY (a private Xvfb); without one the sets are skipped. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "PVViews.h"

/* The tags PVViews.m gives the control and the text of an item that
   holds both. */
enum { ControlTag = 1, TextTag = 2 };

/* Stands in for the PVViewer: remembers what the toolbar told it. */
@interface TestOwner : NSObject <PVViewsOwner>
{
@public
  int tool;
  int clicks;
  NSString *searched;
}
@end

@implementation TestOwner
- (void) toolClicked: (PVTool)t
{
  tool = t;
  clicks++;
}
- (NSUInteger) sidebarCount
{
  return 0;
}
- (NSImage *) sidebarThumbnail: (NSUInteger)index
{
  return nil;
}
- (NSSize) sidebarThumbnailSize: (NSUInteger)index
{
  return NSZeroSize;
}
- (NSString *) sidebarLabel: (NSUInteger)index
{
  return @"";
}
- (void) sidebarChose: (NSUInteger)index
{
}
- (BOOL) viewKeyDown: (NSEvent *)event
{
  return NO;
}
- (void) pagesScrolled
{
}
- (void) searchFor: (NSString *)text
{
  ASSIGN (searched, text);
}
- (BOOL) sidebarEditsPages
{
  return NO;
}
- (void) sidebarPerform: (SEL)action
{
}
- (BOOL) sidebarValidates: (SEL)action
{
  return NO;
}
- (void) sidebarMovePages: (NSIndexSet *)indexes before: (NSUInteger)index
{
}
- (NSData *) sidebarPDFDataOfPages: (NSIndexSet *)indexes
{
  return nil;
}
- (BOOL) sidebarInsertPDFData: (NSData *)data before: (NSUInteger)index
{
  return NO;
}
- (BOOL) sidebarInsertFiles: (NSArray *)paths before: (NSUInteger)index
{
  return NO;
}
- (void) dealloc
{
  RELEASE (searched);
  [super dealloc];
}
@end

/* The item in the toolbar with this identifier. */
static NSToolbarItem *
ItemNamed (NSToolbar *toolbar, NSString *identifier)
{
  NSEnumerator *e = [[toolbar items] objectEnumerator];
  NSToolbarItem *item;

  while ((item = [e nextObject]) != nil)
    {
      if ([[item itemIdentifier] isEqual: identifier])
        {
          return item;
        }
    }
  return nil;
}

/* The control of a one-control item, which sits in a plain view. */
static id
ControlNamed (NSToolbar *toolbar, NSString *identifier)
{
  return [[ItemNamed (toolbar, identifier) view] viewWithTag: ControlTag];
}

/* Clicks a segment the way the control reports it to its target. */
static void
ClickSegment (NSSegmentedControl *c, NSInteger segment)
{
  [c setSelectedSegment: segment];
  [c sendAction: [c action] to: [c target]];
}

int
main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  BOOL haveDisplay = getenv ("DISPLAY") != NULL;

  if (haveDisplay)
    {
      GSTestUsePlainTheme ();
      [NSApplication sharedApplication];
    }

  START_SET ("the items")
    TestOwner *owner;
    PVToolbar *controller;
    NSToolbar *toolbar;
    id<NSToolbarDelegate> delegate;
    NSArray *defaults, *allowed, *expected;
    NSEnumerator *e;
    NSString *identifier;
    BOOL allAllowed = YES, allMade = YES;
    NSString *configKey = [@"NSToolbar Config "
                            stringByAppendingString: PVToolbarIdentifier];

    if (!haveDisplay)
      {
        SKIP ("no DISPLAY: the toolbar's controls need a display")
      }
    owner = [[TestOwner new] autorelease];
    controller = [[[PVToolbar alloc] initWithOwner: owner] autorelease];
    toolbar = [controller toolbar];
    delegate = (id<NSToolbarDelegate>) controller;

    PASS (toolbar != nil, "the controller makes a toolbar");
    PASS ([[toolbar identifier] isEqualToString: PVToolbarIdentifier],
          "the toolbar has the stable identifier its layout is saved under");
    PASS ([toolbar delegate] == delegate,
          "the controller is the toolbar's delegate");
    PASS ([toolbar allowsUserCustomization],
          "the person may rearrange the toolbar");
    PASS ([toolbar autosavesConfiguration],
          "the arrangement and whether it is shown are remembered");
    if ([[NSUserDefaults standardUserDefaults] objectForKey: configKey]
        == nil)
      {
        PASS ([toolbar displayMode] == NSToolbarDisplayModeIconOnly,
              "a new toolbar shows the controls without labels");
      }

    defaults = [delegate toolbarDefaultItemIdentifiers: toolbar];
    expected = [NSArray arrayWithObjects: PVToolbarSidebarItemIdentifier,
                        PVToolbarZoomItemIdentifier,
                        PVToolbarRotateItemIdentifier,
                        PVToolbarInfoItemIdentifier,
                        PVToolbarSlideshowItemIdentifier,
                        PVToolbarExportItemIdentifier,
                        NSToolbarFlexibleSpaceItemIdentifier,
                        PVToolbarMatchesItemIdentifier,
                        PVToolbarSearchItemIdentifier, nil];
    PASS ([defaults isEqualToArray: expected],
          "sidebar, zoom and the four commands at the left, matches and"
          " search at the right");
    PASS ([defaults isEqualToArray: [PVToolbar defaultItemIdentifiers]],
          "the delegate answers with the class's own list");

    allowed = [delegate toolbarAllowedItemIdentifiers: toolbar];
    e = [defaults objectEnumerator];
    while ((identifier = [e nextObject]) != nil)
      {
        if (![allowed containsObject: identifier])
          {
            allAllowed = NO;
          }
        if (![identifier hasPrefix: @"NSToolbar"])
          {
            NSToolbarItem *item = [delegate toolbar: toolbar
                              itemForItemIdentifier: identifier
                          willBeInsertedIntoToolbar: YES];

            if (item == nil || [item view] == nil
                || [[item label] length] == 0
                || ![[item itemIdentifier] isEqual: identifier])
              {
                allMade = NO;
              }
          }
      }
    PASS (allAllowed, "every default item is an allowed one");
    PASS (allMade, "every default item exists, labeled, with its control");
    PASS ([allowed containsObject: NSToolbarSpaceItemIdentifier]
          && [allowed containsObject: NSToolbarSeparatorItemIdentifier],
          "spaces and separators may be added");
    PASS ([delegate toolbar: toolbar
          itemForItemIdentifier: @"PVNoSuchItem"
      willBeInsertedIntoToolbar: YES] == nil,
          "an unknown identifier gives no item");
    PASS ([[[delegate toolbar: toolbar
               itemForItemIdentifier: PVToolbarSidebarItemIdentifier
           willBeInsertedIntoToolbar: YES] toolTip]
            isEqualToString: @"Show or hide the sidebar"],
          "the sidebar item has a tooltip");
    [controller invalidate];
  END_SET ("the items")

  START_SET ("the controls in a window")
    TestOwner *owner;
    PVToolbar *controller;
    NSToolbar *toolbar;
    NSWindow *window;
    NSSegmentedControl *c;
    NSView *pair;
    NSSearchField *field;
    NSToolbarItem *search;
    int clicks;

    if (!haveDisplay)
      {
        SKIP ("no DISPLAY: the toolbar's controls need a display")
      }
    owner = [[TestOwner new] autorelease];
    controller = [[[PVToolbar alloc] initWithOwner: owner] autorelease];
    toolbar = [controller toolbar];
    window = [[NSWindow alloc]
               initWithContentRect: NSMakeRect (0, 0, 700, 400)
                         styleMask: NSTitledWindowMask
                           backing: NSBackingStoreBuffered
                             defer: YES];
    [window setReleasedWhenClosed: NO];
    [window setToolbar: toolbar];

    PASS ([[toolbar items] count] == 9, "the window's toolbar has nine items");

    c = ControlNamed (toolbar, PVToolbarSidebarItemIdentifier);
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolSidebar, "the sidebar button reaches the viewer");

    pair = [ItemNamed (toolbar, PVToolbarZoomItemIdentifier) view];
    c = [pair viewWithTag: ControlTag];
    ClickSegment (c, 1);
    PASS (owner->tool == PVToolZoomIn, "+ zooms in");
    PASS ([c selectedSegment] < 0 || ![c isSelectedForSegment: 1],
          "the zoom button does not stay lit after the click");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolZoomOut, "- zooms out");
    [controller setZoomText: @"250%"];
    PASS ([[[pair viewWithTag: TextTag] stringValue] isEqualToString: @"250%"],
          "the zoom shows as text next to its buttons");

    /* Unrelated commands are not joined: each is a button of its own */
    c = ControlNamed (toolbar, PVToolbarRotateItemIdentifier);
    PASS ([c segmentCount] == 1, "rotate is a button of its own");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolRotate, "and rotates");
    PASS (![c isSelectedForSegment: 0], "without staying lit");
    c = ControlNamed (toolbar, PVToolbarInfoItemIdentifier);
    PASS ([c segmentCount] == 1, "info is a button of its own");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolInfo, "and shows the info");
    c = ControlNamed (toolbar, PVToolbarSlideshowItemIdentifier);
    PASS ([c segmentCount] == 1, "slideshow is a button of its own");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolSlides, "and starts the slideshow");
    c = ControlNamed (toolbar, PVToolbarExportItemIdentifier);
    PASS ([c segmentCount] == 1, "export is a button of its own");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolShare, "and exports");
    PASS ([[ItemNamed (toolbar, PVToolbarZoomItemIdentifier) view]
             viewWithTag: ControlTag] != nil
          && [[[ItemNamed (toolbar, PVToolbarZoomItemIdentifier) view]
                viewWithTag: ControlTag] segmentCount] == 2,
          "zoom out and in stay joined as a pair");

    pair = [ItemNamed (toolbar, PVToolbarMatchesItemIdentifier) view];
    PASS ([[pair viewWithTag: ControlTag] isHidden] && [[pair viewWithTag: TextTag] isHidden],
          "no match count or arrows while not searching");
    [controller setMatchText: @"3 of 12"];
    PASS (![[pair viewWithTag: ControlTag] isHidden]
          && [[[pair viewWithTag: TextTag] stringValue] isEqualToString: @"3 of 12"],
          "the count and the arrows show while searching");
    c = [pair viewWithTag: ControlTag];
    ClickSegment (c, 1);
    PASS (owner->tool == PVToolNextMatch, "the down arrow finds the next");
    ClickSegment (c, 0);
    PASS (owner->tool == PVToolPreviousMatch,
          "the up arrow finds the previous");
    [controller setMatchText: nil];
    PASS ([[pair viewWithTag: ControlTag] isHidden],
          "the arrows go away when the search ends");

    search = ItemNamed (toolbar, PVToolbarSearchItemIdentifier);
    field = ControlNamed (toolbar, PVToolbarSearchItemIdentifier);
    PASS ([search minSize].width < [search maxSize].width,
          "the search field narrows only when the window is narrow");
    PASS (NSEqualSizes ([ItemNamed (toolbar, PVToolbarMatchesItemIdentifier)
                                   minSize],
                        [ItemNamed (toolbar, PVToolbarMatchesItemIdentifier)
                                   maxSize]),
          "the search field is the one item that changes width, as the"
          " toolbar hands out spare width in one pass");
    [controller setSearchText: @"words"];
    PASS ([[field stringValue] isEqualToString: @"words"]
          && [[controller searchText] isEqualToString: @"words"],
          "the viewer can put text into the search field");
    [field setStringValue: @"other"];
    [field sendAction: [field action] to: [field target]];
    PASS ([owner->searched isEqualToString: @"other"]
          && [[controller searchText] isEqualToString: @"other"],
          "searching passes the field's text to the viewer");

    [controller setSidebarOn: YES];
    c = ControlNamed (toolbar, PVToolbarSidebarItemIdentifier);
    PASS ([c isSelectedForSegment: 0], "the sidebar button shows it is on");

    [controller invalidate];
    clicks = owner->clicks;
    ClickSegment (c, 0);
    PASS (owner->clicks == clicks,
          "a closed window's toolbar no longer reaches its viewer");
    PASS ([[toolbar items] count] == 9,
          "and keeps its items, which the next window's toolbar copies");
    [window setToolbar: nil];
    [window close];
    [window release];
  END_SET ("the controls in a window")

  START_SET ("a window opened after another closed")
    TestOwner *owner;
    PVToolbar *controller;
    NSWindow *window;

    if (!haveDisplay)
      {
        SKIP ("no DISPLAY: the toolbar's controls need a display")
      }
    owner = [[TestOwner new] autorelease];
    controller = [[[PVToolbar alloc] initWithOwner: owner] autorelease];
    window = [[NSWindow alloc]
               initWithContentRect: NSMakeRect (0, 0, 700, 400)
                         styleMask: NSTitledWindowMask
                           backing: NSBackingStoreBuffered
                             defer: YES];
    [window setReleasedWhenClosed: NO];
    [window setToolbar: [controller toolbar]];
    PASS ([[[controller toolbar] items] count] == 9,
          "the new window's toolbar has all nine items");
    ClickSegment (ControlNamed ([controller toolbar],
                                PVToolbarSidebarItemIdentifier), 0);
    PASS (owner->tool == PVToolSidebar && owner->clicks == 1,
          "and its controls reach the new viewer");
    [controller invalidate];
    [window setToolbar: nil];
    [window close];
    [window release];
  END_SET ("a window opened after another closed")

  [arp release];
  return 0;
}
