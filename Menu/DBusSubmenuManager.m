/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "DBusSubmenuManager.h"
#import "MenuQuitController.h"
#import "DBusConnection.h"
#import "DBusMenuParser.h"
#import "DBusMenuActionHandler.h"
#import <objc/runtime.h>

/* A submenu holds its delegate weakly; the delegate is attached to the
   submenu so that it lives exactly as long as the submenu does.  A table of
   its own kept every delegate of every menu ever built until the application
   quit, and freed it under a submenu still in use when it did. */
static char kSubmenuDelegateKey;

static NSString * const DBusMenuInterface = @"com.canonical.dbusmenu";

/* While a menu opens the pointer is held: a program that hangs must not
   hold it for long. */
static const int OpeningReplyTimeout = 500;

/* How long an opening menu waits for the program to change it.  Firefox
   answers at once and fills the menu when it draws its next frame. */
static const int OpeningChangeTimeout = 100;

@implementation DBusSubmenuManager

+ (void)setupSubmenu:(NSMenu *)submenu
         forMenuItem:(NSMenuItem *)menuItem
         serviceName:(NSString *)serviceName
          objectPath:(NSString *)objectPath
      dbusConnection:(GNUDBusConnection *)dbusConnection
              itemId:(NSNumber *)itemId
{
    if (!submenu || !menuItem || !serviceName || !objectPath || !dbusConnection || !itemId) {
        NSDebugLog(@"DBusSubmenuManager: ERROR: Missing required parameters for submenu setup");
        return;
    }
    
    NSDebugLog(@"DBusSubmenuManager: ===== SETTING UP SUBMENU DELEGATE =====");
    NSDebugLog(@"DBusSubmenuManager: Setting up submenu delegate for item ID %@", itemId);
    NSDebugLog(@"DBusSubmenuManager: Menu item title: '%@'", [menuItem title]);
    NSDebugLog(@"DBusSubmenuManager: Service: %@", serviceName);
    NSDebugLog(@"DBusSubmenuManager: Object path: %@", objectPath);
    NSDebugLog(@"DBusSubmenuManager: DBus connection: %@", dbusConnection ? @"available" : @"nil");
    NSDebugLog(@"DBusSubmenuManager: Submenu has %lu existing items", (unsigned long)[[submenu itemArray] count]);
    
    // Set up submenu delegate for AboutToShow handling
    DBusSubmenuDelegate *delegate = [[DBusSubmenuDelegate alloc] 
                                   initWithServiceName:serviceName 
                                            objectPath:objectPath 
                                        dbusConnection:dbusConnection 
                                                itemId:itemId];
    
    [submenu setDelegate:delegate];
    NSDebugLog(@"DBusSubmenuManager: Successfully set delegate for submenu");
    
    objc_setAssociatedObject(submenu, &kSubmenuDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    
    // Attach the submenu to the menu item
    [menuItem setSubmenu:submenu];
    
    // Verify the submenu was set
    NSMenu *verifySubmenu = [menuItem submenu];
    if (verifySubmenu) {
        NSDebugLog(@"DBusSubmenuManager: SUCCESS: Submenu verified - attached submenu has %lu items", 
              (unsigned long)[[verifySubmenu itemArray] count]);
        NSDebugLog(@"DBusSubmenuManager: Submenu delegate: %@", [verifySubmenu delegate]);
    } else {
        NSDebugLog(@"DBusSubmenuManager: ERROR: setSubmenu failed - menu item has no submenu!");
    }
    NSDebugLog(@"DBusSubmenuManager: ===== SUBMENU DELEGATE SETUP COMPLETE =====");
}

@end

// MARK: - DBusSubmenuDelegate Implementation

@implementation DBusSubmenuDelegate

- (id)initWithServiceName:(NSString *)serviceName 
               objectPath:(NSString *)objectPath 
           dbusConnection:(GNUDBusConnection *)dbusConnection 
                   itemId:(NSNumber *)itemId
{
    self = [super init];
    if (self) {
        NSDebugLog(@"DBusSubmenuDelegate: ===== INITIALIZING DELEGATE =====");
        NSDebugLog(@"DBusSubmenuDelegate: Creating delegate for item ID %@", itemId);
        NSDebugLog(@"DBusSubmenuDelegate: Service: %@", serviceName);
        NSDebugLog(@"DBusSubmenuDelegate: Object path: %@", objectPath);
        NSDebugLog(@"DBusSubmenuDelegate: DBus connection: %@", dbusConnection ? @"available" : @"nil");
        
        self.serviceName = serviceName;
        self.objectPath = objectPath;
        self.dbusConnection = dbusConnection; // Weak reference
        self.itemId = itemId;
        
        NSDebugLog(@"DBusSubmenuDelegate: Delegate initialization complete for item ID %@", self.itemId);
        NSDebugLog(@"DBusSubmenuDelegate: ===== DELEGATE READY FOR ABOUTTOSHOW =====");
    }
    return self;
}

/* The program's layout item for menu now: programs renumber their items, so
   the id the menu was made with may be gone. */
- (NSArray *)currentLayoutItemOfMenu:(NSMenu *)menu
{
    NSMenu *parent = [menu supermenu];
    NSInteger index = [parent indexOfItemWithSubmenu:menu];
    if (parent == nil || index < 0) {
        return nil;
    }
    return [DBusMenuActionHandler currentLayoutItemForMenuItem:(NSMenuItem *)[parent itemAtIndex:index]
                                                   serviceName:self.serviceName
                                                    objectPath:self.objectPath
                                                dbusConnection:self.dbusConnection];
}

- (void)sendEvent:(NSString *)event
{
    [self.dbusConnection callMethod:@"Event"
                          onService:self.serviceName
                         objectPath:self.objectPath
                          interface:DBusMenuInterface
                          arguments:[NSArray arrayWithObjects:self.itemId, event, @"",
                                     [NSNumber numberWithUnsignedInt:0], nil]];
}

- (BOOL)takeCurrentItemIdOfMenu:(NSMenu *)menu
{
    NSArray *item = [self currentLayoutItemOfMenu:menu];
    if (item == nil) {
        return NO;
    }
    self.itemId = [item objectAtIndex:0];
    return YES;
}

/* Programs fill or correct a menu when it opens, some on AboutToShow
   (Electron, Qt), some on the "opened" event (Firefox).  Both are sent, and
   what the program exports then is what the menu shows: AboutToShow's answer
   is no help, Electron says NO after filling the menu. */
- (void)menuWillOpen:(NSMenu *)menu
{
    int usualTimeout = self.dbusConnection.replyTimeout;
    self.dbusConnection.replyTimeout = OpeningReplyTimeout;
    if ([self takeCurrentItemIdOfMenu:menu]) {
        [self.dbusConnection awaitSignalOfInterface:DBusMenuInterface
                                         objectPath:self.objectPath
                                            timeout:OpeningChangeTimeout
                                         afterCalls:^{
            [self.dbusConnection callMethod:@"AboutToShow"
                                  onService:self.serviceName
                                 objectPath:self.objectPath
                                  interface:DBusMenuInterface
                                  arguments:[NSArray arrayWithObject:self.itemId]];
            [self sendEvent:@"opened"];
        }];
        NSArray *item = [self currentLayoutItemOfMenu:menu];
        if (item != nil) {
            self.itemId = [item objectAtIndex:0];
            [self fillSubmenu:menu withChildren:[item objectAtIndex:2]];
        }
    }
    self.dbusConnection.replyTimeout = usualTimeout;
}

/* Firefox keeps rebuilding an opened menu on every change until it is told
   that the menu was closed. */
- (void)menuDidClose:(NSMenu *)menu
{
    int usualTimeout = self.dbusConnection.replyTimeout;
    self.dbusConnection.replyTimeout = OpeningReplyTimeout;
    if ([self takeCurrentItemIdOfMenu:menu]) {
        [self sendEvent:@"closed"];
    }
    self.dbusConnection.replyTimeout = usualTimeout;
}

- (void)menu:(NSMenu *)menu willHighlightItem:(NSMenuItem *)item
{
    // Called when an item is about to be highlighted
    // This could be used for additional dynamic loading if needed
}

- (NSRect)confinementRectForMenu:(NSMenu *)menu onScreen:(NSScreen *)screen
{
    // Return the screen frame - let the menu display anywhere on screen
    return [screen frame];
}

- (void)fillSubmenu:(NSMenu *)submenu withChildren:(id)children
{
    if (![children isKindOfClass:[NSArray class]]) {
        return;
    }
    /* A closed menu still knows the submenu that was open in it, to show it
       again; that one goes away with the items, and following the pointer
       would then reach a freed menu. */
    [[submenu attachedMenu] close];
    [submenu removeAllItems];
    [DBusMenuParser addItemsFromLayoutChildren:children
                                        toMenu:submenu
                                   serviceName:self.serviceName
                                    objectPath:self.objectPath
                                dbusConnection:self.dbusConnection];
    /* A Quit moved to the application menu stays there. */
    [[MenuQuitController sharedController] menuWasRefilled:submenu];
}

@end
