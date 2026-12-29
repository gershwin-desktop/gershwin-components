/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which program is the session's workspace application, the one Log Out
   ends when Menu runs without a session supervisor: the session's exported
   choice first, then the user's setting, else Workspace.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuWorkspaceApplication.h"

static NSUserDefaults *Defaults(NSString *value)
{
  NSUserDefaults *defaults = [[[NSUserDefaults alloc] init] autorelease];
  NSMutableDictionary *domain = [NSMutableDictionary dictionary];
  if (value != nil)
    {
      [domain setObject: value forKey: MenuWorkspaceApplicationKey];
    }
  [defaults removeVolatileDomainForName: @"t_MenuWorkspaceApplication"];
  [defaults setVolatileDomain: domain forName: @"t_MenuWorkspaceApplication"];
  [defaults setSearchList: [NSArray arrayWithObject: @"t_MenuWorkspaceApplication"]];
  return defaults;
}

/* The process's own PATH, where the setting's program is looked for. */
static NSDictionary *Env(NSString *value)
{
  NSMutableDictionary *env = [NSMutableDictionary dictionary];
  NSString *path = [[[NSProcessInfo processInfo] environment] objectForKey: @"PATH"];
  if (path != nil)
    {
      [env setObject: path forKey: @"PATH"];
    }
  if (value != nil)
    {
      [env setObject: value forKey: @"GERSHWIN_WORKSPACE_APP"];
    }
  return env;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* sh is on every system the tests run on; a made-up name is on none. */
  NSString *installed = @"sh";

  START_SET("the workspace application")
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(nil), Defaults(nil)), @"Workspace",
      "without a choice it is Workspace");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(@"WorkspaceNext"), Defaults(nil)),
      @"WorkspaceNext", "the session's exported choice is taken as it is");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(@"WorkspaceNext"), Defaults(@"Workspace")),
      @"WorkspaceNext", "the session's choice wins over the setting");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(nil), Defaults(installed)), installed,
      "without a session the user's setting is taken");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(@""), Defaults(installed)), installed,
      "an empty export counts as none");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(nil), Defaults(@"NoSuchWorkspaceApp")),
      @"Workspace", "a setting naming nothing installed means Workspace, as in the session");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(@"-9 Menu"), Defaults(nil)), @"Workspace",
      "an export that is not a program name is not used");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(nil), Defaults(@"/bin/sh")), @"Workspace",
      "a path is not a program name");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(nil), Defaults(@".hidden")), @"Workspace",
      "a dot name is not a program name");
    PASS_EQUAL(MenuWorkspaceApplicationName(Env(@"-KILL"), Defaults(nil)), @"Workspace",
      "an option is not a program name");
  END_SET("the workspace application")

  [arp release];
  return 0;
}
