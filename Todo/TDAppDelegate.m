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
  NSMenu *fileMenu = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"File", nil)] autorelease];
  NSMenu *editMenu = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Edit", nil)] autorelease];
  NSMenu *windowMenu = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Window", nil)] autorelease];
  id <NSMenuItem> item;

  item = [appMenu addItemWithTitle: NSLocalizedString(@"About Todo", nil) action: @selector(orderFrontStandardAboutPanel:) keyEquivalent: @""];
  [item setTarget: NSApp];
  [appMenu addItem: [NSMenuItem separatorItem]];
  item = [appMenu addItemWithTitle: NSLocalizedString(@"Preferences...", nil) action: @selector(showPreferences:) keyEquivalent: @","];
  [item setTarget: self];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: NSLocalizedString(@"Hide Todo", nil) action: @selector(hide:) keyEquivalent: @"h"];
  [appMenu addItemWithTitle: NSLocalizedString(@"Hide Others", nil) action: @selector(hideOtherApplications:) keyEquivalent: @""];
  [appMenu addItemWithTitle: NSLocalizedString(@"Show All", nil) action: @selector(unhideAllApplications:) keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: NSLocalizedString(@"Quit Todo", nil) action: @selector(terminate:) keyEquivalent: @"q"];
  [mainMenu setSubmenu: appMenu forItem: [mainMenu addItemWithTitle: @"Todo" action: NULL keyEquivalent: @""]];

  item = [fileMenu addItemWithTitle: NSLocalizedString(@"New Task", nil) action: @selector(newTask:) keyEquivalent: @"n"];
  [item setTarget: _mainWindowController];
  item = [fileMenu addItemWithTitle: NSLocalizedString(@"New List", nil) action: @selector(newList:) keyEquivalent: @"N"];
  [item setTarget: _mainWindowController];
  [fileMenu addItem: [NSMenuItem separatorItem]];
  item = [fileMenu addItemWithTitle: NSLocalizedString(@"Sync Now", nil) action: @selector(syncNow:) keyEquivalent: @"r"];
  [item setTarget: _mainWindowController];
  [mainMenu setSubmenu: fileMenu forItem: [mainMenu addItemWithTitle: NSLocalizedString(@"File", nil) action: NULL keyEquivalent: @""]];

  [editMenu addItemWithTitle: NSLocalizedString(@"Cut", nil) action: @selector(cut:) keyEquivalent: @"x"];
  [editMenu addItemWithTitle: NSLocalizedString(@"Copy", nil) action: @selector(copy:) keyEquivalent: @"c"];
  [editMenu addItemWithTitle: NSLocalizedString(@"Paste", nil) action: @selector(paste:) keyEquivalent: @"v"];
  [editMenu addItemWithTitle: NSLocalizedString(@"Select All", nil) action: @selector(selectAll:) keyEquivalent: @"a"];
  [mainMenu setSubmenu: editMenu forItem: [mainMenu addItemWithTitle: NSLocalizedString(@"Edit", nil) action: NULL keyEquivalent: @""]];

  [windowMenu addItemWithTitle: NSLocalizedString(@"Minimize", nil) action: @selector(performMiniaturize:) keyEquivalent: @"m"];
  [windowMenu addItemWithTitle: NSLocalizedString(@"Zoom", nil) action: @selector(performZoom:) keyEquivalent: @""];
  [windowMenu addItemWithTitle: NSLocalizedString(@"Close", nil) action: @selector(performClose:) keyEquivalent: @"w"];
  [mainMenu setSubmenu: windowMenu forItem: [mainMenu addItemWithTitle: NSLocalizedString(@"Window", nil) action: NULL keyEquivalent: @""]];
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
