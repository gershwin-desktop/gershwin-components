/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "SPController.h"
#import "SPCatalog.h"

/* YES if a running instance took over. */
static BOOL
SPForward(NSString *target)
{
  BOOL forwarded = NO;

  NS_DURING
    {
      NSConnection *connection = [NSConnection
        connectionWithRegisteredName: kSystemPreferencesServiceName
                                host: nil];
      id proxy;

      [connection setRequestTimeout: 5];
      [connection setReplyTimeout: 5];
      proxy = [connection rootProxy];
      if (proxy != nil)
        {
          [proxy setProtocolForProxy: @protocol(SystemPreferencesService)];
          [proxy openPane: target];
          forwarded = YES;
        }
    }
  NS_HANDLER
    {
      /* A name left behind by a process that is gone. */
      NSLog(@"Cannot reach the running instance: %@", localException);
    }
  NS_ENDHANDLER
  return forwarded;
}

static void
SPAddItem(NSMenu *menu, NSString *title, SEL action, NSString *key)
{
  [menu addItemWithTitle: NSLocalizedString(title, @"")
                  action: action
           keyEquivalent: key];
}

static NSMenu *
SPAddSubmenu(NSMenu *menu, NSString *title)
{
  NSMenu *submenu = [[[NSMenu alloc] init] autorelease];

  SPAddItem(menu, title, NULL, @"");
  [submenu setTitle: NSLocalizedString(title, @"")];
  [menu setSubmenu: submenu
           forItem: [menu itemWithTitle: NSLocalizedString(title, @"")]];
  return submenu;
}

static void
SPMakeMenu(void)
{
  NSMenu *menu = [[[NSMenu alloc] init] autorelease];
  NSMenu *sub;

  sub = SPAddSubmenu(menu, @"Info");
  SPAddItem(sub, @"Info Panel...",
    @selector(orderFrontStandardInfoPanel:), @"");
  SPAddItem(sub, @"Help...", @selector(showHelp:), @"?");
  sub = SPAddSubmenu(menu, @"Edit");
  SPAddItem(sub, @"Cut", @selector(cut:), @"x");
  SPAddItem(sub, @"Copy", @selector(copy:), @"c");
  SPAddItem(sub, @"Paste", @selector(paste:), @"v");
  SPAddItem(sub, @"Select All", @selector(selectAll:), @"a");
  sub = SPAddSubmenu(menu, @"Windows");
  SPAddItem(sub, @"Arrange in Front", @selector(arrangeInFront:), @"");
  SPAddItem(sub, @"Miniaturize Window", @selector(performMiniaturize:), @"m");
  SPAddItem(sub, @"Close Window", @selector(performClose:), @"w");
  [NSApp setWindowsMenu: sub];
  [NSApp setServicesMenu: SPAddSubmenu(menu, @"Services")];
  SPAddItem(menu, @"Hide", @selector(hide:), @"h");
  SPAddItem(menu, @"Hide Others", @selector(hideOtherApplications:), @"H");
  SPAddItem(menu, @"Show All", @selector(unhideAllApplications:), @"");
  SPAddItem(menu, @"Quit", @selector(terminate:), @"q");
  [NSApp setMainMenu: menu];
}

int
main(int argc, const char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *target = SPTargetFromArguments(
    [[NSProcessInfo processInfo] arguments]);
  SystemPreferences *controller;

  if (SPForward(target))
    {
      [pool release];
      return 0;
    }
  [NSApplication sharedApplication];
  controller = [[SystemPreferences alloc] initWithTarget: target];
  [controller registerService];
  [NSApp setDelegate: (id)controller];
  SPMakeMenu();
  [NSApp run];
  [controller release];
  [pool release];
  return 0;
}
