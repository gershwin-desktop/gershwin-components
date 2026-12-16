/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The items of a menu tree, submenus included, that an importer's action
   handler set up itself (their target is handler) and that have a key
   equivalent: the ones whose shortcuts the importer registers again when an
   application's cached menu is shown.  Everything else in the tree - above
   all Menu's own system menu, which sits in every application's menu - keeps
   its target, action and shortcut. */
NSArray *MenuItemsWithShortcutsHandledBy(NSArray *items, id handler);

/* The key under which an item's D-Bus details sit in its representedObject. */
extern NSString *const MenuDBusInfoKey;

/* The representedObject of a D-Bus menu item set up for the given service,
   path and connection, built from the one it has now (existing): the D-Bus
   item id the parser stored, or the details of an earlier set-up.  An item
   whose details already name the same service, path and connection gets
   existing back unchanged.  The shortcuts of a cached menu are set up again
   on every switch to its window, so details are never wrapped in details:
   nesting them grew Menu by a dictionary pair per item and switch. */
NSDictionary *MenuDBusItemRepresentedObject(id existing, NSString *serviceName,
                                            NSString *objectPath, id connection);
