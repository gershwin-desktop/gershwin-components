/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuShortcutItems.h"

static void MenuShortcutItemsCollect(NSArray *items, id handler, NSMutableArray *found)
{
    /* A snapshot: [NSMenu itemArray] is the menu's live array in GNUstep,
       and the menu can change while it is walked (the system menu is still
       being filled, for one), which would abort the walk midway. */
    NSArray *snapshot = [items copy];
    for (NSMenuItem *item in snapshot) {
        if ([item target] == handler && [[item keyEquivalent] length] > 0) {
            [found addObject:item];
        }
        if ([item hasSubmenu]) {
            MenuShortcutItemsCollect([[item submenu] itemArray], handler, found);
        }
    }
}

NSArray *MenuItemsWithShortcutsHandledBy(NSArray *items, id handler)
{
    NSMutableArray *found = [NSMutableArray array];
    MenuShortcutItemsCollect(items, handler, found);
    return found;
}

NSString *const MenuDBusInfoKey = @"dbusInfo";

NSDictionary *MenuDBusItemRepresentedObject(id existing, NSString *serviceName,
                                            NSString *objectPath, id connection)
{
    id itemId = existing;
    if ([existing isKindOfClass:[NSDictionary class]]) {
        NSDictionary *info = [(NSDictionary *)existing objectForKey:MenuDBusInfoKey];
        if ([info isKindOfClass:[NSDictionary class]]) {
            if ([[info objectForKey:@"serviceName"] isEqual:serviceName]
                && [[info objectForKey:@"objectPath"] isEqual:objectPath]
                && [info objectForKey:@"dbusConnection"] == connection) {
                return existing;
            }
            /* Set up before for another service: keep only the item id. */
            itemId = [info objectForKey:@"itemId"];
        }
    }
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                 serviceName, @"serviceName",
                                 objectPath, @"objectPath",
                                 connection, @"dbusConnection",
                                 nil];
    if (itemId != nil) {
        [info setObject:itemId forKey:@"itemId"];
    }
    return [NSDictionary dictionaryWithObject:info forKey:MenuDBusInfoKey];
}
