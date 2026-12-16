/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuExtraEnabledPreference.h"

NSString *const MenuExtraEnabledKey = @"GSMenuExtraEnabled";

BOOL MenuExtraEnabledFromArguments(NSUserDefaults *defaults)
{
    return [[defaults volatileDomainForName:NSArgumentDomain]
               objectForKey:MenuExtraEnabledKey] != nil;
}

NSSet *MenuExtraEnabledSet(NSUserDefaults *defaults, NSArray<NSString *> *defaultEnabled)
{
    NSArray *saved = [defaults arrayForKey:MenuExtraEnabledKey];
    if (![saved isKindOfClass:[NSArray class]]) {
        return nil;
    }
    if (MenuExtraEnabledFromArguments(defaults)) {
        return [NSSet setWithArray:saved];
    }

    /* An extra that asked to be there from the start (MediaExtra, which a
       media key acts on) is put into the saved set the first time it is
       seen, so that it appears in the menu bar without the user having to
       go looking for it.  It is added to the user's own set, not shown in
       spite of it: unticking it afterwards removes it for good, exactly as
       unticking any other extra does. */
    NSMutableSet *enabled = [NSMutableSet setWithArray:saved];
    NSUInteger addedCount = 0;
    for (NSString *identifier in defaultEnabled) {
        if (![enabled containsObject:identifier]) {
            [enabled addObject:identifier];
            addedCount++;
        }
    }
    if (addedCount > 0) {
        [defaults setObject:[enabled allObjects] forKey:MenuExtraEnabledKey];
        [defaults synchronize];
        NSLog(@"GSMenuExtra: added %lu default-enabled extra(s) to the saved set (%lu enabled in all)",
              (unsigned long)addedCount, (unsigned long)[enabled count]);
    }
    return enabled;
}
