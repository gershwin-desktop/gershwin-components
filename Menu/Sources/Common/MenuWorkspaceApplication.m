/*
  * Copyright (c) 2026 Simon Peter
  *
  * SPDX-License-Identifier:BSD-2-Clause
  */

#import "MenuWorkspaceApplication.h"

NSString *const MenuWorkspaceApplicationKey = @"GershwinWorkspaceApplication";

static NSString *const MenuDefaultWorkspaceApplication = @"Workspace";

/* A program name, never a path, an option or anything a shell would
 * expand: the name ends up in a killall command line. */
static BOOL IsProgramName(NSString *name)
{
    static NSCharacterSet *forbidden = nil;

    if (![name isKindOfClass:[NSString class]] || [name length] == 0 || [name hasPrefix:@"."]
        || [name hasPrefix:@"-"]) {
        return NO;
    }
    if (forbidden == nil) {
        forbidden = [[NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-"] invertedSet];
    }
    return [name rangeOfCharacterFromSet:forbidden].location == NSNotFound;
}

static BOOL IsInstalled(NSString *name, NSDictionary *environment)
{
    NSMutableArray *dirs = [NSMutableArray array];
    NSString *path = [environment objectForKey:@"PATH"];
    NSFileManager *fm = [NSFileManager defaultManager];

    if ([path length] > 0) {
        [dirs addObjectsFromArray:[path componentsSeparatedByString:@":"]];
    }
    /* Where the session finds the desktop's programs, also when Menu was
       started from a shell without the GNUstep paths. */
    [dirs addObject:@"/System/Library/Tools"];
    for (NSString *dir in dirs) {
        if ([dir length] > 0
            && [fm isExecutableFileAtPath:[dir stringByAppendingPathComponent:name]]) {
            return YES;
        }
    }
    return NO;
}

NSString *MenuWorkspaceApplicationName(NSDictionary *environment, NSUserDefaults *defaults)
{
    NSString *exported = [environment objectForKey:@"GERSHWIN_WORKSPACE_APP"];
    NSString *chosen = [defaults stringForKey:MenuWorkspaceApplicationKey];

    /* The session already checked its choice when it started it. */
    if (IsProgramName(exported)) {
        return exported;
    }
    if (IsProgramName(chosen) && IsInstalled(chosen, environment)) {
        return chosen;
    }
    return MenuDefaultWorkspaceApplication;
}
