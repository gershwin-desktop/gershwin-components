/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TDAppDelegate.h"
#import "TDMainWindowController.h"
#import "TDPreferencesWindowController.h"

@interface TDAppDelegate ()
- (void)buildMainMenu;
@end

@implementation TDAppDelegate

- (void)applicationDidFinishLaunching: (NSNotification *)notification
{
  /* The menus target the window controller, so it has to exist first. */
  _mainWindowController = [[TDMainWindowController alloc] init];
  [self buildMainMenu];
  [_mainWindowController showWindow];

  /* Best-effort: without a gist ID/token yet (first launch) this just
   * leaves the status line saying so, and the local cache (if any) is
   * already what -init loaded. */
  [_mainWindowController fetchRemoteChanges];
}

- (void)buildMainMenu
{
  NSMenu *mainMenu = [[[NSMenu alloc] initWithTitle: @"MainMenu"] autorelease];
  NSMenu *appMenu = [[[NSMenu alloc] initWithTitle: @"Todo"] autorelease];
  NSMenu *fileMenu = [[[NSMenu alloc] initWithTitle: @"File"] autorelease];
  NSMenu *editMenu = [[[NSMenu alloc] initWithTitle: @"Edit"] autorelease];
  NSMenu *windowMenu = [[[NSMenu alloc] initWithTitle: @"Window"] autorelease];
  id <NSMenuItem> item;

  item = [appMenu addItemWithTitle: @"About Todo" action: @selector(orderFrontStandardAboutPanel:) keyEquivalent: @""];
  [item setTarget: NSApp];
  [appMenu addItem: [NSMenuItem separatorItem]];
  item = [appMenu addItemWithTitle: @"Preferences..." action: @selector(showPreferences:) keyEquivalent: @","];
  [item setTarget: self];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: @"Hide Todo" action: @selector(hide:) keyEquivalent: @"h"];
  [appMenu addItemWithTitle: @"Hide Others" action: @selector(hideOtherApplications:) keyEquivalent: @""];
  [appMenu addItemWithTitle: @"Show All" action: @selector(unhideAllApplications:) keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: @"Quit Todo" action: @selector(terminate:) keyEquivalent: @"q"];
  [mainMenu setSubmenu: appMenu forItem: [mainMenu addItemWithTitle: @"Todo" action: NULL keyEquivalent: @""]];

  item = [fileMenu addItemWithTitle: @"New Task" action: @selector(newTask:) keyEquivalent: @"n"];
  [item setTarget: _mainWindowController];
  item = [fileMenu addItemWithTitle: @"New List" action: @selector(newList:) keyEquivalent: @"N"];
  [item setTarget: _mainWindowController];
  [fileMenu addItem: [NSMenuItem separatorItem]];
  item = [fileMenu addItemWithTitle: @"Sync Now" action: @selector(syncNow:) keyEquivalent: @"r"];
  [item setTarget: _mainWindowController];
  [mainMenu setSubmenu: fileMenu forItem: [mainMenu addItemWithTitle: @"File" action: NULL keyEquivalent: @""]];

  [editMenu addItemWithTitle: @"Cut" action: @selector(cut:) keyEquivalent: @"x"];
  [editMenu addItemWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @"c"];
  [editMenu addItemWithTitle: @"Paste" action: @selector(paste:) keyEquivalent: @"v"];
  [editMenu addItemWithTitle: @"Select All" action: @selector(selectAll:) keyEquivalent: @"a"];
  [mainMenu setSubmenu: editMenu forItem: [mainMenu addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""]];

  [windowMenu addItemWithTitle: @"Minimize" action: @selector(performMiniaturize:) keyEquivalent: @"m"];
  [windowMenu addItemWithTitle: @"Zoom" action: @selector(performZoom:) keyEquivalent: @""];
  [windowMenu addItemWithTitle: @"Close" action: @selector(performClose:) keyEquivalent: @"w"];
  [mainMenu setSubmenu: windowMenu forItem: [mainMenu addItemWithTitle: @"Window" action: NULL keyEquivalent: @""]];
  [NSApp setWindowsMenu: windowMenu];

  [NSApp setMainMenu: mainMenu];
}

- (void)showPreferences: (id)sender
{
  [[TDPreferencesWindowController sharedController] showWindow];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)app
{
  return YES;
}

@end
