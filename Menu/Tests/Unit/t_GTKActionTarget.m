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

  [arp release];
  return 0;
}
