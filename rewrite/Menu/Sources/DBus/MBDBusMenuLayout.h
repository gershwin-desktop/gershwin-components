/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "MBMenuNode.h"

/* The com.canonical.dbusmenu layout, as GetLayout answers it, decoded by
 * MBDBus: an item is [id, {properties}, [children]].  Pure functions on
 * those values, so a program's malformed answer is dropped here and never
 * reaches the bar (Q165), and the source only moves values around. */

/* Submenus nest a few levels deep in practice; the bound only keeps a
   program that answers every AboutToShow with another empty submenu from
   keeping Menu busy (Q156). */
enum { MBDBusMenuMaxDepth = 6 };

/* The shortcuts each program showed, per item id: Chromium leaves them
   out of the layouts of some windows (incognito, popups) and they are
   filled in from another window of the same program (Q231).  At most 32
   programs are kept. */
@interface MBDBusShortcutMemory : NSObject
- (void)rememberKey:(NSString *)key modifiers:(NSUInteger)modifiers
            service:(NSString *)service item:(NSNumber *)item;
/* NO when nothing is remembered. */
- (BOOL)recallService:(NSString *)service item:(NSNumber *)item key:(NSString **)key
            modifiers:(NSUInteger *)modifiers;

/* The same with the item's title.  Ids are not stable between the windows
   of a program (a window with other history entries numbers its items
   differently), so an id's entry counts only for the title it was made
   for, and an item whose id says nothing (or something else) is found by
   its title. */
- (void)rememberKey:(NSString *)key modifiers:(NSUInteger)modifiers
            service:(NSString *)service item:(NSNumber *)item title:(NSString *)title;
- (BOOL)recallService:(NSString *)service item:(NSNumber *)item title:(NSString *)title
                  key:(NSString **)key modifiers:(NSUInteger *)modifiers;

/* Counts the times something new or different was remembered, so a caller
   can tell that menus it built earlier lack what is known now. */
@property (nonatomic, readonly) NSUInteger changes;

/* The entries kept for service; stays below a bound however long the
   program runs. */
- (NSUInteger)entriesForService:(NSString *)service;
@end

/* An item's properties (also from the older array of one-entry
   dictionaries); empty for anything else. */
NSDictionary *MBDBusItemProperties(id item);

/* A label without its mnemonic markers: "_" goes, "__" is an underscore. */
NSString *MBDBusMenuLabel(id label);

/* An item of a foreign program that opens no submenu; key (nil: none) and
   modifiers as the program names them. */
MBMenuNode *MBDBusMenuItem(NSString *title, NSString *key, NSUInteger modifiers, BOOL enabled,
                           MBMenuState state, id token);

/* The program's menus as one root node, its children the bar's menus.
   Items that are invisible or malformed are left out; separators by their
   type; a submenu by its children or children-display, always enabled
   (programs disable a parent before AboutToShow, Q166); check and radio
   items by toggle-state; the shortcut from "shortcut", "accel",
   "accelerator" or "key-binding" (Q233), remembered and recalled through
   memory (may be nil), Control shown as Command (Q232).  Leaves carry the
   token {"dbus": YES, "service", "path", "id", "titles", "places"}
   (titles: the item's title path from the bar down, places: which of the
   items with the same title it is at each step, Q162); separators around
   items left out are not shown first, last or twice; an item with a key is
   handled by Menu's grab (the program's own accelerators went with its
   exported menu bar). */
MBMenuNode *MBDBusMenuFromLayout(id layout, NSString *service, NSString *path,
                                 MBDBusShortcutMemory *memory);

/* The ids of the visible submenus without children (Electron fills them
   only on AboutToShow, Q156), at most maxDepth levels below layout; the
   root is never one. */
NSArray *MBDBusLayoutHoles(id layout, NSUInteger maxDepth);

/* layout with the children of item replaced by those of subtree (a
   GetLayout of item); layout itself when item is not in it. */
id MBDBusLayoutReplacingChildren(id layout, NSNumber *item, id subtree);

/* layout with ItemsPropertiesUpdated applied: updated [[id, {props}]]
   merged into the items, removed [[id, [names]]] taken out. */
id MBDBusLayoutWithProperties(id layout, NSArray *updated, NSArray *removed);

/* The id the program uses now for the visible item at titles (top-level
   menu first) and places (a history lists pages of the same title) in
   layout, nil when there is none (Q162). */
NSNumber *MBDBusLayoutItemAt(id layout, NSArray *titles, NSArray *places);

/* The item with id in layout, nil when there is none. */
NSArray *MBDBusLayoutItem(id layout, NSNumber *item);
