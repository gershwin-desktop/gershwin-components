/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Stands in for the Menu preference pane ticking items: writes the
 * enabled list (and the order, as the pane does) into Menu's defaults
 * domain and posts the pane's distributed notification, as
 * MenuPrefPane's -writeEnabledState does.  Both Menus react to it (Q377).
 *
 *   pane-client IDENTIFIER...   the old menu extras' identifiers ticked
 */

#import <Foundation/Foundation.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSString *domainName = @"io.github.gershwin-desktop.Menu";
        NSMutableArray *ticked = [NSMutableArray array];
        for (int i = 1; i < argc; i++) {
            [ticked addObject:[NSString stringWithUTF8String:argv[i]]];
        }
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults synchronize];
        NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
            [defaults persistentDomainForName:domainName] ?: @{}];
        domain[@"GSMenuExtraEnabled"] = ticked;
        domain[@"GSMenuExtraOrder"] = ticked;
        [defaults setPersistentDomain:domain forName:domainName];
        [defaults synchronize];
        [[NSDistributedNotificationCenter defaultCenter]
            postNotificationName:@"io.github.gershwin-desktop.Menu.ExtrasChanged"
                          object:nil userInfo:nil deliverImmediately:YES];
    }
    return 0;
}
