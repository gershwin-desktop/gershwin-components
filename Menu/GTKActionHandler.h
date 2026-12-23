/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@class GNUDBusConnection;

/**
 * GTKActionHandler
 * 
 * Handles GTK-style action activation using org.gtk.Actions interface.
 * This is separate from the Canonical dbusmenu action handling.
 */
@interface GTKActionHandler : NSObject

// Set up action handling for a GTK menu item (full method)
+ (void)setupActionForMenuItem:(NSMenuItem *)menuItem
                    actionName:(NSString *)actionName
                   serviceName:(NSString *)serviceName
                    actionPath:(NSString *)actionPath
                dbusConnection:(GNUDBusConnection *)dbusConnection;

// GTK menu item action handler
+ (void)gtkMenuItemAction:(id)sender;

/* Runs an action (its name with its target, see GTKActionNameWithTarget) of
 * the program in front; a click and the item's shortcut both come here. */
+ (BOOL)activateAction:(NSString *)actionWithTarget
             onService:(NSString *)serviceName
              menuPath:(NSString *)menuPath
        dbusConnection:(GNUDBusConnection *)dbusConnection;

/* Asks the program which of its actions are enabled and what state they
 * have, and shows it in the items: disabled, check mark, radio mark. */
+ (void)showStatesInMenu:(NSMenu *)menu
                ofWindow:(unsigned long)windowId
               onService:(NSString *)serviceName
                menuPath:(NSString *)menuPath
          dbusConnection:(GNUDBusConnection *)dbusConnection;

@end
