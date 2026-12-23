/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "GTKActionHandler.h"
#import "GTKActionTarget.h"
#import "DBusConnection.h"
#import "X11ShortcutManager.h"
#import "DBusMenuShortcutParser.h"
#import "MenuUtils.h"
#import "WindowMonitor.h"
#import <objc/runtime.h>

/* Where an item's action is exported, attached to the item: titles repeat
   ("Delete" for a row and for a table), so they cannot name an item. */
static char kGTKItemServiceKey;
static char kGTKItemActionPathKey;
static char kGTKItemConnectionKey;

@implementation GTKActionHandler

+ (void)setupActionForMenuItem:(NSMenuItem *)menuItem
                    actionName:(NSString *)actionName
                   serviceName:(NSString *)serviceName
                    actionPath:(NSString *)actionPath
                dbusConnection:(GNUDBusConnection *)dbusConnection
{
    if (!menuItem || !actionName || !serviceName || !actionPath || !dbusConnection) {
        NSDebugLLog(@"gwcomp", @"GTKActionHandler: ERROR: Missing required parameters for GTK action setup");
        return;
    }
    
    [menuItem setTarget:[GTKActionHandler class]];
    [menuItem setAction:@selector(gtkMenuItemAction:)];
    
    /* The name with its target, kept for registering the shortcut again */
    [menuItem setRepresentedObject:actionName];
    objc_setAssociatedObject(menuItem, &kGTKItemServiceKey, serviceName,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(menuItem, &kGTKItemActionPathKey, actionPath,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(menuItem, &kGTKItemConnectionKey, dbusConnection,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    
    NSDebugLog(@"GTKActionHandler: Set up GTK action for menu item '%@' (action=%@, service=%@, path=%@)", 
          [menuItem title], actionName, serviceName, actionPath);
    
    // Register shortcut with X11ShortcutManager if this menu item has a key equivalent
    NSString *keyEquivalent = [menuItem keyEquivalent];
    if (keyEquivalent && [keyEquivalent length] > 0) {
        NSUInteger modifierMask = [menuItem keyEquivalentModifierMask];
        NSDebugLog(@"GTKActionHandler: Registering shortcut for menu item '%@': key='%@' modifiers=%lu", 
              [menuItem title], keyEquivalent, (unsigned long)modifierMask);
        
        BOOL hasCtrl = (modifierMask & NSControlKeyMask) != 0;

        if ([DBusMenuShortcutParser shouldRegisterGlobalShortcutForKey:keyEquivalent
                                                            modifiers:modifierMask]) {
            // Transform Ctrl+key shortcuts to Alt+key for global registration
            // This allows GIMP's Ctrl-N to be accessible globally as Alt-N
            NSUInteger globalModifierMask = modifierMask;
            if (hasCtrl) {
                // Replace Ctrl with Alt for global registration
                globalModifierMask = (modifierMask & ~NSControlKeyMask) | NSAlternateKeyMask;
                NSDebugLog(@"GTKActionHandler: Transforming Ctrl+%@ to Alt+%@ for global access", 
                      keyEquivalent, keyEquivalent);
            }
            
            // Create a temporary menu item with the global shortcut for registration
            NSMenuItem *globalMenuItem = [[NSMenuItem alloc] initWithTitle:[menuItem title]
                                                                   action:[menuItem action]
                                                            keyEquivalent:keyEquivalent];
            [globalMenuItem setKeyEquivalentModifierMask:globalModifierMask];
            [globalMenuItem setTarget:[menuItem target]];
            
            [[X11ShortcutManager sharedManager] registerShortcutForMenuItem:globalMenuItem
                                                                serviceName:serviceName
                                                                 objectPath:actionPath
                                                                 actionName:actionName
                                                             dbusConnection:dbusConnection];
        } else {
            NSDebugLog(@"GTKActionHandler: Skipping registration of key '%@' for menu item '%@' - it would be grabbed from every application",
                  keyEquivalent, [menuItem title]);
        }
    }
}

+ (void)gtkMenuItemAction:(id)sender
{
    NSMenuItem *menuItem = (NSMenuItem *)sender;
    NSString *actionName = [menuItem representedObject];
    NSString *serviceName = objc_getAssociatedObject(menuItem, &kGTKItemServiceKey);
    NSString *actionPath = objc_getAssociatedObject(menuItem, &kGTKItemActionPathKey);
    GNUDBusConnection *dbusConnection = objc_getAssociatedObject(menuItem, &kGTKItemConnectionKey);
    if (!actionName || !serviceName || !actionPath || !dbusConnection) {
        NSLog(@"GTKActionHandler: no action for menu item '%@'", [menuItem title]);
        return;
    }
    
    // Check if this is Unity protocol (protocol 0) vs GTK protocol (protocol 1)
    // Even if the action name has "unity." prefix, modern applications like leafpad
    // still use GTK Actions interface, NOT the Unity Event interface
    BOOL isUnityProtocol = [actionPath containsString:@"/com/canonical/dbusmenu"] && ![actionPath containsString:@"/org/appmenu/gtk"];
    
    if (isUnityProtocol) {
        // Unity actions are triggered by sending "clicked" events to menu items;
        // the action name is the menu item ID (negative integer)
        NSString *itemId = nil;
        GTKActionTargetResolve(actionName, actionPath, nil, nil, &itemId, NULL);
        [dbusConnection callMethod:@"Event"
                         onService:serviceName
                        objectPath:@"/com/canonical/dbusmenu"
                         interface:@"com.canonical.dbusmenu"
                         arguments:@[@([itemId integerValue]),
                                   @"clicked",         // event type
                                   @{},               // empty data dictionary
                                   @((NSUInteger)time(NULL))]]; // timestamp
        return;
    }
    [self activateAction:actionName
               onService:serviceName
                menuPath:actionPath
          dbusConnection:dbusConnection];
}

+ (BOOL)activateAction:(NSString *)actionWithTarget
             onService:(NSString *)serviceName
              menuPath:(NSString *)menuPath
        dbusConnection:(GNUDBusConnection *)dbusConnection
{
    // Refresh the bus name from the current window's X11 properties.  The
    // stored service name is a D-Bus unique name (":1.xx") captured at
    // menu-import time; an app that has since reconnected to D-Bus has a new
    // one, and calling the old one returns "ServiceUnknown".  The stored
    // path is the menu path, which is not where GTK exports most
    // actions: GTKActionTargetResolve picks the path from the window's.
    NSString *applicationPath = nil;
    NSString *windowPath = nil;
    unsigned long activeWindowId = [[WindowMonitor sharedMonitor] currentActiveWindow];
    if (activeWindowId != 0) {
        NSString *freshBusName = [MenuUtils getWindowProperty:activeWindowId
                                                     atomName:@"_GTK_UNIQUE_BUS_NAME"];
        if ([freshBusName length] > 0) {
            serviceName = freshBusName;
        }
        NSString *freshMenuPath = [MenuUtils getWindowProperty:activeWindowId
                                                      atomName:@"_GTK_MENUBAR_OBJECT_PATH"];
        if ([freshMenuPath length] > 0) {
            menuPath = freshMenuPath;
        }
        applicationPath = [MenuUtils getWindowProperty:activeWindowId
                                              atomName:@"_GTK_APPLICATION_OBJECT_PATH"];
        windowPath = [MenuUtils getWindowProperty:activeWindowId
                                         atomName:@"_GTK_WINDOW_OBJECT_PATH"];
    }
    NSString *action = nil;
    id target = nil;
    GTKActionSplitTarget(actionWithTarget, &action, &target);
    NSString *exportedName = nil;
    NSString *exportedPath = nil;
    GTKActionTargetResolve(action, menuPath, applicationPath, windowPath,
                           &exportedName, &exportedPath);
    NSDebugLLog(@"gwcomp", @"GTKActionHandler: Activating %@ (target %@) on %@ %@",
                exportedName, target, serviceName, exportedPath);

    /* Only a target is a parameter: the program itself toggles the state of
       a check item, and refuses a parameter its action does not take. */
    id result = [dbusConnection callGTKActivateMethod:exportedName
                                            parameter:target != nil ? @[target] : @[]
                                         platformData:@{@"desktop-startup-id": @""}
                                            onService:serviceName
                                           objectPath:exportedPath];
    return result != nil;
}

static void ShowStates(NSMenu *menu, NSArray * (^describe)(NSString *action))
{
    for (NSMenuItem *item in [menu itemArray]) {
        if ([item submenu] != nil) {
            ShowStates([item submenu], describe);
        } else if ([item target] == [GTKActionHandler class]) {
            NSString *action = nil;
            id target = nil;
            GTKActionSplitTarget([item representedObject], &action, &target);
            NSArray *description = describe(action);
            [item setEnabled:GTKActionItemIsEnabled(description)];
            [item setState:GTKActionItemIsOn(description, target) ? NSOnState : NSOffState];
        }
    }
}

+ (void)showStatesInMenu:(NSMenu *)menu
                ofWindow:(unsigned long)windowId
               onService:(NSString *)serviceName
                menuPath:(NSString *)menuPath
          dbusConnection:(GNUDBusConnection *)dbusConnection
{
    NSString *applicationPath = [MenuUtils getWindowProperty:windowId
                                                    atomName:@"_GTK_APPLICATION_OBJECT_PATH"];
    NSString *windowPath = [MenuUtils getWindowProperty:windowId
                                               atomName:@"_GTK_WINDOW_OBJECT_PATH"];
    /* One call for each group of actions, however many items it has */
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    ShowStates(menu, ^NSArray *(NSString *action) {
        NSString *name = nil;
        NSString *path = nil;
        GTKActionTargetResolve(action, menuPath, applicationPath, windowPath, &name, &path);
        NSDictionary *group = [groups objectForKey:path];
        if (group == nil) {
            group = GTKActionDescriptions([dbusConnection callMethod:@"DescribeAll"
                                                           onService:serviceName
                                                          objectPath:path
                                                           interface:@"org.gtk.Actions"
                                                           arguments:@[]]) ?: @{};
            [groups setObject:group forKey:path];
        }
        return [group objectForKey:name];
    });
}

@end
