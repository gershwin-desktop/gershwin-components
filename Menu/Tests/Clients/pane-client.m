/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Stands in for the Menu preference pane ticking or unticking an item:
 * writes the item's "StatusItem Visible" key into Menu's defaults domain
 * and posts the pane's distributed notification, as MenuPrefPane's
 * -writeItem:shown: does.  Menu shows or hides the item at once (Q377).
 *
 *   pane-client IDENTIFIER YES|NO   the status item's bundle identifier
 */

#import <Foundation/Foundation.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: pane-client IDENTIFIER YES|NO\n");
            return 64;
        }
        NSString *domainName = @"io.github.gershwin-desktop.Menu";
        NSString *key = [@"StatusItem Visible " stringByAppendingString:
            [NSString stringWithUTF8String:argv[1]]];
        BOOL shown = [[NSString stringWithUTF8String:argv[2]] boolValue];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults synchronize];
        NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
            [defaults persistentDomainForName:domainName] ?: @{}];
        domain[key] = @(shown);
        [defaults setPersistentDomain:domain forName:domainName];
        [defaults synchronize];
        [[NSDistributedNotificationCenter defaultCenter]
            postNotificationName:@"io.github.gershwin-desktop.Menu.ExtrasChanged"
                          object:nil userInfo:nil deliverImmediately:YES];
    }
    return 0;
}
