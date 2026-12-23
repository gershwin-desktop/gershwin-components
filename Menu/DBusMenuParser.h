/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@class GNUDBusConnection;

@interface DBusMenuParser : NSObject

// Parse the complete DBus menu result into an NSMenu
+ (NSMenu *)parseMenuFromDBusResult:(id)result serviceName:(NSString *)serviceName;

// Parse the complete DBus menu result into an NSMenu with action support
+ (NSMenu *)parseMenuFromDBusResult:(id)result 
                        serviceName:(NSString *)serviceName 
                         objectPath:(NSString *)objectPath 
                     dbusConnection:(GNUDBusConnection *)dbusConnection;

// Parse a layout item (recursive)
+ (NSMenu *)parseLayoutItem:(id)layoutItem 
                     isRoot:(BOOL)isRoot 
                serviceName:(NSString *)serviceName 
                 objectPath:(NSString *)objectPath 
             dbusConnection:(GNUDBusConnection *)dbusConnection;

/* Adds the items of a submenu's layout children to menu, without the
   separators a program leaves around items it hides: none stands first,
   last or next to another one. */
+ (void)addItemsFromLayoutChildren:(NSArray *)children
                            toMenu:(NSMenu *)menu
                       serviceName:(NSString *)serviceName
                        objectPath:(NSString *)objectPath
                    dbusConnection:(GNUDBusConnection *)dbusConnection;

// Create a menu item from a layout item
+ (NSMenuItem *)createMenuItemFromLayoutItem:(id)layoutItem 
                                 serviceName:(NSString *)serviceName 
                                  objectPath:(NSString *)objectPath 
                              dbusConnection:(GNUDBusConnection *)dbusConnection;

// Convert DBus properties array to NSDictionary
+ (NSDictionary *)convertPropertiesToDictionary:(id)propertiesObj;

// Cleanup method
+ (void)cleanup;

// The shortcuts kept for a program's sibling windows; stays below a bound
// however often the program renumbers its menu.
+ (NSUInteger)cachedShortcutCountForService:(NSString *)serviceName;

@end
