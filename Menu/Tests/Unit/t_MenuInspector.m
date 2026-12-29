/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The inspector the scenario suite reads: menus described as property lists
   without asking their delegates, the source of each menu of the bar, the
   event log and its paging, the snapshot of a source, and the service a
   test runner connects to. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MenuInspector.h"
#import "GSTestPlainTheme.h"

#include <stdlib.h>
#include <unistd.h>
#include <ctype.h>

/* Counts every question a menu delegate gets: describing must ask none. */
@interface AskedDelegate : NSObject
{
@public
  int asked;
}
@end

@implementation AskedDelegate
- (NSInteger) numberOfItemsInMenu: (NSMenu *)menu
{
  asked++;
  return 0;
}
- (void) menuNeedsUpdate: (NSMenu *)menu
{
  asked++;
}
@end

@interface FakeSource : NSObject <MenuInspectorSource>
{
@public
  NSMenu *menu;
}
@end

@implementation FakeSource
- (NSDictionary *) inspectorBarState
{
  return @{@"shows": @"windowMenus", @"window": @(4242), @"pid": @(77),
           @"applicationName": @"Stand-in Editor"};
}
- (NSMenu *) inspectorShownMenu
{
  return menu;
}
- (NSArray *) inspectorExtras
{
  return @[@{@"identifier": @"clock", @"width": @(60)}];
}
- (NSRect) inspectorBarFrame
{
  return NSMakeRect(0, 1056, 1920, 24);
}
@end

static NSMenuItem *Item(NSString *title, NSString *key, NSUInteger mask)
{
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: key] autorelease];
  [item setKeyEquivalentModifierMask: mask];
  return item;
}

static NSMenu *SampleMenu(AskedDelegate *delegate)
{
  NSMenu *bar = [[[NSMenu alloc] initWithTitle: @"Stand-in Editor"] autorelease];
  [bar setAutoenablesItems: NO];
  NSMenu *file = [[[NSMenu alloc] initWithTitle: @"File"] autorelease];
  [file setAutoenablesItems: NO];
  [file addItem: Item(@"New Document", @"n", NSCommandKeyMask)];
  [file addItem: [NSMenuItem separatorItem]];
  NSMenuItem *saveAs = Item(@"Save As...", @"s", NSCommandKeyMask | NSShiftKeyMask);
  [saveAs setEnabled: NO];
  [file addItem: saveAs];
  NSMenuItem *ruler = Item(@"Show Ruler", @"", 0);
  [ruler setState: NSOnState];
  [file addItem: ruler];
  NSMenuItem *mixed = Item(@"Bold Selection", @"", 0);
  [mixed setState: NSMixedState];
  [file addItem: mixed];
  NSMenuItem *fileItem = Item(@"File", @"", 0);
  [fileItem setSubmenu: file];
  [bar addItem: fileItem];

  NSMenu *recent = [[[NSMenu alloc] initWithTitle: @"Recent Items"] autorelease];
  [recent setDelegate: (id)delegate];
  NSMenuItem *recentItem = Item(@"Recent Items", @"", 0);
  [recentItem setSubmenu: recent];
  [file addItem: recentItem];
  return bar;
}


/* Asks the service from a thread of its own, as a runner in another process
   would, while the main thread is busy in a run loop mode. */
@interface TrackingAsker : NSObject
{
@public
  NSString *name;
  volatile BOOL answered;
}
- (void) ask;
@end

@implementation TrackingAsker
- (void) ask
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *connection = [NSConnection connectionWithRegisteredName: name
                                                                   host: nil
                                                        usingNameServer: [NSMessagePortNameServer sharedInstance]];
  [connection setRequestTimeout: 3.0];
  [connection setReplyTimeout: 3.0];
  NS_DURING
    {
      id<MenuInspecting> proxy = (id<MenuInspecting>)[connection rootProxy];
      answered = ([[proxy snapshot] objectForKey: @"pid"] != nil);
    }
  NS_HANDLER
    {
      answered = NO;
    }
  NS_ENDHANDLER
  [pool release];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [[NSUserDefaults standardUserDefaults] registerDefaults:
    @{@"MenuInspectorEnabled": @YES}];
  /* Menus need the application, and it a display: the private one of
     Tests/run-unit.sh. */
  const char *display = getenv("DISPLAY");
  if (display != NULL && display[0] == '\0')
    {
      display = NULL;
    }
  if (display != NULL)
    {
      GSTestUsePlainTheme();
      [NSApplication sharedApplication];
    }

  START_SET("a menu described as property lists")
    if (display == NULL)
      SKIP("no DISPLAY: menus need the application, run under xvfb-run")
    AskedDelegate *delegate = [[AskedDelegate new] autorelease];
    NSDictionary *d = [MenuInspector describeMenu: SampleMenu(delegate)];
    PASS_EQUAL([d objectForKey: @"title"], @"Stand-in Editor", "the bar's title is kept");
    NSArray *top = [d objectForKey: @"items"];
    PASS([top count] == 1, "one top-level menu");
    NSDictionary *file = [[top objectAtIndex: 0] objectForKey: @"submenu"];
    NSArray *items = [file objectForKey: @"items"];
    PASS([items count] == 6, "every item of the submenu, separators included");
    NSDictionary *newDoc = [items objectAtIndex: 0];
    PASS_EQUAL([newDoc objectForKey: @"key"], @"n", "the key equivalent");
    PASS_EQUAL([newDoc objectForKey: @"modifiers"], (@[@"command"]), "its modifiers by name");
    PASS([[newDoc objectForKey: @"enabled"] boolValue], "an enabled item says so");
    PASS_EQUAL([items objectAtIndex: 1], (@{@"separator": @YES}), "a separator is only a separator");
    NSDictionary *saveAs = [items objectAtIndex: 2];
    PASS(![[saveAs objectForKey: @"enabled"] boolValue], "a disabled item says so");
    PASS_EQUAL([saveAs objectForKey: @"modifiers"], (@[@"shift", @"command"]),
               "several modifiers in a fixed order");
    PASS_EQUAL([[items objectAtIndex: 3] objectForKey: @"state"], @"on", "a checked item");
    PASS_EQUAL([[items objectAtIndex: 4] objectForKey: @"state"], @"mixed", "a mixed item");
    PASS([[items objectAtIndex: 0] objectForKey: @"state"] == nil, "an unchecked item has no state");
    PASS([[items objectAtIndex: 1] objectForKey: @"key"] == nil, "no key without a key equivalent");
    PASS(delegate->asked == 0, "describing asks no menu delegate to fill a submenu");
    PASS_EQUAL([MenuInspector describeMenu: nil], (@{}), "no menu is an empty answer");
  END_SET("a menu described as property lists")

  START_SET("the source of each menu of the bar")
    if (display == NULL)
      SKIP("no DISPLAY: menus need the application, run under xvfb-run")
    NSMenu *bar = SampleMenu([[AskedDelegate new] autorelease]);
    NSMenuItem *fileItem = [bar itemAtIndex: 0];
    PASS([MenuInspector sourceOfItem: fileItem] == nil, "an item nobody noted has no source");
    MenuInspectorNoteSource(bar, @"dbusmenu");
    PASS_EQUAL([MenuInspector sourceOfItem: fileItem], @"dbusmenu",
               "the protocol manager's note names the source of each top-level item");
    NSMenuItem *added = Item(@"Stand-in Editor", @"", 0);
    [bar insertItem: added atIndex: 0];
    NSArray *top = [[MenuInspector describeBarMenu: bar] objectForKey: @"items"];
    PASS_EQUAL([[top objectAtIndex: 0] objectForKey: @"source"], @"menu",
               "a menu no importer gave is Menu's own");
    PASS_EQUAL([[top objectAtIndex: 1] objectForKey: @"source"], @"dbusmenu",
               "the importer's menu keeps its source in the bar");
    NSArray *fileItems = [[[top objectAtIndex: 1] objectForKey: @"submenu"] objectForKey: @"items"];
    PASS([[fileItems objectAtIndex: 0] objectForKey: @"source"] == nil,
         "items inside a menu carry no source of their own");
    NSArray *plain = [[MenuInspector describeMenu: bar] objectForKey: @"items"];
    PASS([[plain objectAtIndex: 0] objectForKey: @"source"] == nil,
         "describeMenu names only noted sources");
    [MenuInspector noteSource: @"toolkitModule" forItem: fileItem];
    PASS_EQUAL([MenuInspector sourceOfItem: fileItem], @"toolkitModule",
               "a later note replaces the source");
    MenuInspectorNoteSource(nil, @"gnustep");
    PASS(YES, "no menu, nothing noted");
  END_SET("the source of each menu of the bar")

  START_SET("the event log")
    MenuInspector *inspector = [[MenuInspector new] autorelease];
    NSDictionary *none = [inspector eventsSince: 0];
    PASS([[none objectForKey: @"events"] count] == 0 && [[none objectForKey: @"next"] intValue] == 0,
         "nothing noted, nothing answered");
    double before = [MenuInspector monotonicMilliseconds];
    [inspector noteEvent: @"focus" details: @{@"window": @(17)}];
    [inspector noteEvent: @"state" details: @{@"shows": @"addedMenu"}];
    NSDictionary *two = [inspector eventsSince: 0];
    NSArray *events = [two objectForKey: @"events"];
    PASS([events count] == 2 && [[two objectForKey: @"next"] intValue] == 2, "both events, in order");
    PASS_EQUAL([[events objectAtIndex: 0] objectForKey: @"kind"], @"focus", "the kind is kept");
    PASS_EQUAL([[events objectAtIndex: 0] objectForKey: @"window"], @(17), "the details are kept");
    PASS([[[events objectAtIndex: 0] objectForKey: @"time"] doubleValue] >= before,
         "each event has the monotonic time");
    NSDictionary *later = [inspector eventsSince: 1];
    PASS([[later objectForKey: @"events"] count] == 1, "asking from an index gives only the newer events");
    PASS([[[inspector eventsSince: 2] objectForKey: @"events"] count] == 0, "nothing new, nothing answered");
    for (int i = 0; i < 2100; i++)
      {
        [inspector noteEvent: @"menu" details: nil];
      }
    NSDictionary *all = [inspector eventsSince: 0];
    PASS([[all objectForKey: @"events"] count] == 2000, "a long session keeps only the newest events");
    PASS([[all objectForKey: @"next"] intValue] == 2102, "the index still counts every event");
  END_SET("the event log")

  START_SET("the snapshot and the service")
    if (display == NULL)
      SKIP("no DISPLAY: menus need the application, run under xvfb-run")
    PASS([MenuInspector isEnabled], "enabled by the default");
    FakeSource *source = [[FakeSource new] autorelease];
    source->menu = SampleMenu([[AskedDelegate new] autorelease]);
    MenuInspector *inspector = [MenuInspector sharedInspector];
    PASS([inspector startWithSource: source], "the service starts");
    PASS(![inspector startWithSource: source], "a second start does nothing");
    NSDictionary *snap = [inspector snapshot];
    PASS_EQUAL([snap objectForKey: @"implementation"], @"Menu", "it says which Menu answers");
    PASS_EQUAL([snap objectForKey: @"shows"], @"windowMenus", "the bar state of the source");
    PASS_EQUAL([snap objectForKey: @"applicationName"], @"Stand-in Editor", "the name shown");
    PASS_EQUAL([[snap objectForKey: @"menu"] objectForKey: @"title"], @"Stand-in Editor",
               "the shown menu, described");
    PASS_EQUAL([snap objectForKey: @"barFrame"], (@[@0, @1056, @1920, @24]), "the bar's frame");
    PASS([[snap objectForKey: @"extras"] count] == 1, "the extras");
    NSDictionary *firstMenu = [[[snap objectForKey: @"menu"] objectForKey: @"items"] objectAtIndex: 0];
    PASS_EQUAL([firstMenu objectForKey: @"source"], @"menu",
               "the snapshot names the source of each menu of the bar");

    /* The name carries the display's letters and digits (":274" gives
       "274"), so tests on other displays never meet. */
    NSMutableString *suffix = [NSMutableString string];
    for (const char *c = display; *c != '\0'; c++)
      {
        if (isalnum((unsigned char)*c))
          {
            [suffix appendFormat: @"%c", *c];
          }
      }
    NSString *name = [NSString stringWithFormat: @"%@.%@", MenuInspectorServiceName, suffix];
    id<MenuInspecting> proxy = (id<MenuInspecting>)[NSConnection rootProxyForConnectionWithRegisteredName: name
                                                                 host: nil
                                                      usingNameServer: [NSMessagePortNameServer sharedInstance]];
    PASS(proxy != nil, "a runner finds the service under the display's name");
    PASS_EQUAL([[proxy snapshot] objectForKey: @"pid"], @(77), "and reads the snapshot through it");

    /* Menus open in the tracking mode: a runner asking then must still get
       an answer, not wait until the menu closes. */
    TrackingAsker *asker = [[TrackingAsker new] autorelease];
    asker->name = name;
    [NSThread detachNewThreadSelector: @selector(ask) toTarget: asker withObject: nil];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5.0];
    while (!asker->answered && [until timeIntervalSinceNow] > 0)
      {
        [[NSRunLoop currentRunLoop] runMode: NSEventTrackingRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      }
    PASS(asker->answered, "it answers while a menu is open (the tracking run loop mode)");

    MenuInspectorNote(@"focus", @{@"window": @(9)});
    NSArray *noted = [[inspector eventsSince: 0] objectForKey: @"events"];
    PASS([noted count] == 1, "the shared function notes into the shared inspector");
  END_SET("the snapshot and the service")

  [pool release];
  return 0;
}
