/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The widget tree an application reports through UIBridge: finding widgets
   by class, text and tag, the widget under a point, the changes the watch
   loop reports between two trees, and which X windows count as windows of
   an application.  The trees are written here as the JSON parser gives
   them, so no application has to run. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "UITree.h"
#import "X11Support.h"

static NSDictionary *Tree(NSString *buttonTitle, BOOL buttonEnabled, BOOL withField, BOOL withPanel)
{
  NSMutableArray *subviews = [NSMutableArray array];
  [subviews addObject: @{@"object_id": @"b1", @"class": @"NSButton", @"title": buttonTitle,
                         @"enabled": @(buttonEnabled), @"tag": @7,
                         @"screen_frame": @"{{20, 20}, {80, 24}}"}];
  if (withField)
    {
      [subviews addObject: @{@"object_id": @"f1", @"class": @"NSTextField", @"string": @"Search here",
                             @"screen_frame": @"{{120, 20}, {200, 24}}"}];
    }
  [subviews addObject: @{@"object_id": @"h1", @"class": @"NSButton", @"title": @"Hidden Save",
                         @"hidden": @YES, @"screen_frame": @"{{0, 0}, {400, 300}}"}];
  NSMutableArray *windows = [NSMutableArray array];
  [windows addObject: @{@"object_id": @"w1", @"class": @"NSWindow", @"title": @"Document",
                        @"screen_frame": @"{{0, 0}, {400, 300}}",
                        @"contentView": @{@"object_id": @"cv1", @"class": @"NSView",
                                          @"screen_frame": @"{{0, 0}, {400, 300}}",
                                          @"subviews": subviews}}];
  if (withPanel)
    {
      [windows addObject: @{@"object_id": @"w2", @"class": @"NSPanel", @"title": @"Inspector",
                            @"screen_frame": @"{{500, 0}, {200, 200}}"}];
    }
  return @{@"object_id": @"app", @"class": @"NSApplication", @"windows": windows};
}

static NSArray *Types(NSArray *events)
{
  NSMutableArray *types = [NSMutableArray array];
  for (NSDictionary *e in events)
    {
      [types addObject: [e objectForKey: @"type"]];
    }
  return types;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *tree = [Tree(@"Save", YES, YES, YES) retain];

  START_SET("finding a widget")
  PASS_EQUAL([UITreeFindObject(tree, @"button", nil, nil) objectForKey: @"object_id"], @"b1",
             "the class is matched in part and in any case");
  PASS_EQUAL([UITreeFindObject(tree, nil, @"search", nil) objectForKey: @"object_id"], @"f1",
             "a text field is found by its string");
  PASS_EQUAL([UITreeFindObject(tree, @"NSButton", @"save", @7) objectForKey: @"object_id"], @"b1",
             "class, text and tag together");
  PASS(UITreeFindObject(tree, @"NSButton", nil, @8) == nil, "another tag finds nothing");
  PASS_EQUAL([UITreeFindObject(tree, nil, @"inspector", nil) objectForKey: @"object_id"], @"w2",
             "windows are searched too");
  PASS(UITreeFindObject(tree, nil, nil, nil) == nil, "with nothing asked nothing matches");
  PASS(UITreeFindObject(@[@"not", @"a tree"], @"x", nil, nil) == nil, "what is no tree holds nothing");
  END_SET("finding a widget")

  START_SET("finding every widget")
  NSArray *found = UITreeFindWidgets(tree, nil, @"save", nil, NO);
  PASS([found count] == 2, "every match is found, hidden ones too");
  found = UITreeFindWidgets(tree, nil, @"save", nil, YES);
  PASS([found count] == 1 && [[[found objectAtIndex: 0] objectForKey: @"object_id"] isEqual: @"b1"],
       "only visible widgets when asked");
  found = UITreeFindWidgets(tree, @"NS", nil, nil, YES);
  PASS([found count] == 6, "every visible node whose class matches, in tree order");
  PASS_EQUAL([[found objectAtIndex: 0] objectForKey: @"object_id"], @"app", "the root comes first");
  END_SET("finding every widget")

  START_SET("the widget under a point")
  NSDictionary *window = [[tree objectForKey: @"windows"] objectAtIndex: 0];
  PASS_EQUAL([UITreeWidgetAtPoint(window, NSMakePoint(30, 30)) objectForKey: @"object_id"], @"b1",
             "the innermost widget wins");
  PASS_EQUAL([UITreeWidgetAtPoint(window, NSMakePoint(10, 200)) objectForKey: @"object_id"], @"cv1",
             "empty space gives the content view, not the hidden button over it");
  PASS(UITreeWidgetAtPoint(window, NSMakePoint(450, 100)) == nil, "a point outside every frame gives nothing");
  PASS_EQUAL([UITreeWidgetAtPoint(tree, NSMakePoint(30, 30)) objectForKey: @"object_id"], @"b1",
             "from the whole tree, whose root has no frame, as get_widget_at asks");
  PASS_EQUAL([UITreeWidgetAtPoint(tree, NSMakePoint(550, 50)) objectForKey: @"object_id"], @"w2",
             "the second window is found from the root too");
  PASS(UITreeWidgetAtPoint(tree, NSMakePoint(450, 100)) == nil,
       "a point between the windows gives nothing, not the application");
  NSDictionary *stacked = @{@"object_id": @"v", @"screen_frame": @"{{0, 0}, {100, 100}}",
                            @"subviews": @[@{@"object_id": @"under", @"screen_frame": @"{{0, 0}, {50, 50}}"},
                                           @{@"object_id": @"over", @"screen_frame": @"{{10, 10}, {50, 50}}"}]};
  PASS_EQUAL([UITreeWidgetAtPoint(stacked, NSMakePoint(20, 20)) objectForKey: @"object_id"], @"over",
             "of two overlapping siblings the one drawn last, on top");
  END_SET("the widget under a point")

  START_SET("changes between two trees")
  PASS([UITreeChanges(tree, tree) count] == 0, "the same tree has no changes");

  NSArray *changes = UITreeChanges(tree, Tree(@"Save As", NO, YES, YES));
  PASS_EQUAL(Types(changes), (@[@"property_change", @"property_change"]),
             "a renamed and disabled button gives two property changes");
  NSDictionary *first = [changes objectAtIndex: 0];
  PASS_EQUAL([first objectForKey: @"object_id"], @"b1", "the change names the widget");
  PASS_EQUAL([first objectForKey: @"property"], @"enabled", "properties are checked in a fixed order");
  PASS_EQUAL([[changes objectAtIndex: 1] objectForKey: @"old"], @"Save", "the old value is given");
  PASS_EQUAL([[changes objectAtIndex: 1] objectForKey: @"new"], @"Save As", "and the new one");

  changes = UITreeChanges(tree, Tree(@"Save", YES, NO, NO));
  PASS_EQUAL(Types(changes), (@[@"window_removed", @"view_removed"]),
             "a closed panel and a removed field are reported");
  PASS_EQUAL([[changes objectAtIndex: 0] objectForKey: @"title"], @"Inspector", "a removed window keeps its title");
  PASS_EQUAL([[changes objectAtIndex: 1] objectForKey: @"title"], @"", "a widget without title gets an empty one");

  changes = UITreeChanges(Tree(@"Save", YES, NO, NO), tree);
  PASS_EQUAL(Types(changes), (@[@"window_added", @"view_added"]), "opened ones are reported as added");
  PASS_EQUAL([[[changes objectAtIndex: 1] objectForKey: @"object"] objectForKey: @"class"], @"NSTextField",
             "an added widget comes whole");

  NSDictionary *gone = @{@"object_id": @"x", @"class": @"NSWindow", @"title": @"Old"};
  NSDictionary *back = @{@"object_id": @"x", @"class": @"NSWindow"};
  PASS([UITreeChanges(gone, back) count] == 0, "a property that is no longer reported is no change");
  END_SET("changes between two trees")

  START_SET("application windows")
  NSDictionary *normal = @{@"map_state": @2, @"override_redirect": @NO, @"wm_managed": @YES};
  PASS([X11Support isAppWindow: normal], "a viewable managed window without type is one");
  NSMutableDictionary *w = [[normal mutableCopy] autorelease];
  [w setObject: @"_NET_WM_WINDOW_TYPE_DIALOG" forKey: @"net_wm_type"];
  PASS([X11Support isAppWindow: w], "a dialog is one");
  [w setObject: @"_NET_WM_WINDOW_TYPE_UTILITY, _NET_WM_WINDOW_TYPE_NORMAL" forKey: @"net_wm_type"];
  PASS([X11Support isAppWindow: w], "the first of several types decides");
  [w setObject: @"_NET_WM_WINDOW_TYPE_DOCK" forKey: @"net_wm_type"];
  PASS(![X11Support isAppWindow: w], "a dock is not");
  [w setObject: @"_NET_WM_WINDOW_TYPE_DESKTOP" forKey: @"net_wm_type"];
  PASS(![X11Support isAppWindow: w], "the desktop is not");
  w = [[normal mutableCopy] autorelease];
  [w setObject: @1 forKey: @"map_state"];
  PASS(![X11Support isAppWindow: w], "an unmapped window is not");
  w = [[normal mutableCopy] autorelease];
  [w setObject: @YES forKey: @"override_redirect"];
  PASS(![X11Support isAppWindow: w], "a menu or tooltip that bypasses the window manager is not");
  w = [[normal mutableCopy] autorelease];
  [w setObject: @NO forKey: @"wm_managed"];
  PASS(![X11Support isAppWindow: w], "a window nobody manages is not");
  PASS(![X11Support isAppWindow: nil], "no window is not");
  END_SET("application windows")

  [tree release];
  [pool release];
  return 0;
}
