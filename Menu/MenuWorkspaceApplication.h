/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The session's workspace application: the program that draws the desktop
 * and the Dock and opens the file viewers.  It is Workspace unless the user
 * picked another one, such as WorkspaceNext:
 *
 *   defaults write NSGlobalDomain GershwinWorkspaceApplication WorkspaceNext
 *
 * Gershwin.sh (gershwin-system) resolves that choice when the session
 * starts, supervises the program and exports it as GERSHWIN_WORKSPACE_APP,
 * so the session and Menu always mean the same program.  Menu needs it
 * only when it runs without a session supervisor, where Log Out ends the
 * session by ending the workspace application. */

/* The defaults key of the user's choice, in the global domain. */
extern NSString *const MenuWorkspaceApplicationKey;

/* GERSHWIN_WORKSPACE_APP of environment when set; else the program the
 * setting in defaults names, if it is installed (on the PATH of
 * environment or in /System/Library/Tools); else Workspace.  A value that
 * is not a plain program name is never used. */
NSString *MenuWorkspaceApplicationName(NSDictionary *environment, NSUserDefaults *defaults);
