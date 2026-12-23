/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Where a GTK application's menu item is carried out: a click and the item's
   shortcut both send the action there, and a wrong path makes the shortcut
   do nothing ("No such interface org.gtk.Actions").  The paths are those a
   GtkApplication, gedit and appmenu-gtk-module put on their windows, so no
   GTK is needed.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GTKActionTarget.h"

static NSString *gName;
static NSString *gPath;

static void Resolve(NSString *action, NSString *menu, NSString *app, NSString *win)
{
  gName = nil;
  gPath = nil;
  GTKActionTargetResolve(action, menu, app, win, &gName, &gPath);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *menu = @"/org/example/Editor/menus/menubar";
  NSString *app = @"/org/example/Editor";
  NSString *win = @"/org/example/Editor/window/1";

  /* A GtkApplication with a GtkApplicationWindow */
  Resolve(@"app.new", menu, app, win);
  PASS_EQUAL(gName, @"new", "an application action loses its app. prefix");
  PASS_EQUAL(gPath, app, "an application action goes to the application path");

  Resolve(@"win.close", menu, app, win);
  PASS_EQUAL(gName, @"close", "a window action loses its win. prefix");
  PASS_EQUAL(gPath, win, "a window action goes to the window path");

  Resolve(@"save", menu, app, win);
  PASS_EQUAL(gName, @"save", "an action without a group keeps its name");
  PASS_EQUAL(gPath, app, "an action without a group goes to the application path");

  /* gedit, from the paths of its own menu when the window gives none */
  NSString *geditMenu = @"/org/gnome/gedit/menus/menubar";
  Resolve(@"app.quit", geditMenu, nil, nil);
  PASS_EQUAL(gPath, @"/org/gnome/gedit", "gedit's application actions find its application");
  Resolve(@"win.save", geditMenu, nil, nil);
  PASS_EQUAL(gName, @"save", "gedit's window action loses its prefix");
  PASS_EQUAL(gPath, @"/org/gnome/gedit/window/1", "gedit's window actions find its window");
  Resolve(@"win.save", geditMenu, @"/org/gnome/gedit", @"/org/gnome/gedit/window/2");
  PASS_EQUAL(gPath, @"/org/gnome/gedit/window/2",
             "the window gedit names wins over its first window");

  /* appmenu-gtk-module: the menu path carries the actions */
  NSString *unityMenu = @"/com/canonical/menu/3A00007";
  Resolve(@"unity.-Quit", unityMenu, nil, nil);
  PASS_EQUAL(gName, @"-Quit", "a unity. action loses its prefix");
  PASS_EQUAL(gPath, unityMenu, "a unity. action stays on the menu path");
  Resolve(@"unity.-Quit", unityMenu, app, win);
  PASS_EQUAL(gPath, unityMenu, "a unity. action stays on the menu path even with other paths");
  Resolve(@"win.close", unityMenu, nil, nil);
  PASS_EQUAL(gPath, @"/org/appmenu/gtk/window/0",
             "appmenu-gtk-module's window actions go to its window path");

  /* Nothing to go on: the menu path, as before */
  Resolve(@"app.new", menu, nil, nil);
  PASS_EQUAL(gPath, menu, "without an application path the menu path is used");
  Resolve(@"app.new", menu, @"", @"");
  PASS_EQUAL(gPath, menu, "an empty window property counts as none");

  Resolve(@"app.new", menu, app, win);
  GTKActionTargetResolve(@"app.new", menu, app, win, NULL, NULL);
  PASS(YES, "the results may be left out");

  /* An item's target travels with the action's name */
  NSString *name = nil;
  id target = nil;
  NSString *radio = GTKActionNameWithTarget(@"win.align", @"left");
  PASS_EQUAL(radio, @"win.align::left", "a string target is noted as GTK notes it");
  GTKActionSplitTarget(radio, &name, &target);
  PASS_EQUAL(name, @"win.align", "the action's name comes back");
  PASS_EQUAL(target, @"left", "and so does the string target");
  GTKActionSplitTarget(GTKActionNameWithTarget(@"win.zoom", [NSNumber numberWithInt: -2]),
                       &name, &target);
  PASS_EQUAL(name, @"win.zoom", "the name of an action with a number");
  PASS_EQUAL(target, [NSNumber numberWithInt: -2], "an integer target comes back");
  GTKActionSplitTarget(GTKActionNameWithTarget(@"win.dark", [NSNumber numberWithBool: YES]),
                       &name, &target);
  PASS(strcmp([target objCType], @encode(BOOL)) == 0 && [target boolValue],
       "a boolean target comes back as a boolean");
  GTKActionSplitTarget(GTKActionNameWithTarget(@"app.new", nil), &name, &target);
  PASS_EQUAL(name, @"app.new", "an action without a target keeps its name");
  PASS(target == nil, "and has no target");
  GTKActionSplitTarget(@"unity.-Zoom (100)", &name, &target);
  PASS_EQUAL(name, @"unity.-Zoom (100)", "a label in an appmenu-gtk-module name is no target");
  PASS(target == nil, "nor gives it one");

  /* What an item shows, from the reply of DescribeAll */
  NSNumber *yes = [NSNumber numberWithBool: YES];
  NSNumber *no = [NSNumber numberWithBool: NO];
  NSArray *none = [NSArray array];
  NSDictionary *all = GTKActionDescriptions([NSArray arrayWithObjects:
    [NSDictionary dictionaryWithObject:
      [NSArray arrayWithObjects: yes, @"", none, nil] forKey: @"open"],
    [NSDictionary dictionaryWithObject:
      [NSArray arrayWithObjects: no, @"", none, nil] forKey: @"paste"],
    [NSDictionary dictionaryWithObject:
      [NSArray arrayWithObjects: yes, @"", [NSArray arrayWithObject: yes], nil]
                                forKey: @"sidebar"],
    [NSDictionary dictionaryWithObject:
      [NSArray arrayWithObjects: yes, @"s", [NSArray arrayWithObject: @"left"], nil]
                                forKey: @"align"], nil]);
  PASS([all count] == 4, "every action of the reply is described");
  PASS(GTKActionItemIsEnabled([all objectForKey: @"open"]), "an enabled action");
  PASS(!GTKActionItemIsEnabled([all objectForKey: @"paste"]), "a disabled action");
  PASS(!GTKActionItemIsEnabled([all objectForKey: @"gone"]),
       "an action the program does not have is disabled");
  PASS(!GTKActionItemIsOn([all objectForKey: @"open"], nil), "no state, no check mark");
  PASS(GTKActionItemIsOn([all objectForKey: @"sidebar"], nil), "a true state is checked");
  PASS(GTKActionItemIsOn([all objectForKey: @"align"], @"left"),
       "the radio item whose target is the state is on");
  PASS(!GTKActionItemIsOn([all objectForKey: @"align"], @"right"), "the others are off");
  PASS(!GTKActionItemIsOn([all objectForKey: @"align"], nil),
       "a string state alone is no check mark");
  PASS(GTKActionDescriptions(nil) == nil, "no reply, no descriptions");

  [arp release];
  return 0;
}
