/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "DBusMenuActionHandler.h"
#import "MenuQuitController.h"
#import "MenuQuitPolicy.h"
#import "DBusConnection.h"
#import "X11ShortcutManager.h"
#import "DBusMenuShortcutParser.h"
#import "DBusMenuLayout.h"
#import "MenuProfiler.h"
#import "MenuShortcutItems.h"

// DBus info is stored on each NSMenuItem via -setRepresentedObject: with a
// dictionary under MenuDBusInfoKey (MenuShortcutItems.h).  NSMenuItem copies retain the
// representedObject, so the info survives the deep copy performed by
// MenuProtocolManager.prependGNUstepStubIfNeeded (which merges a GNUstep stub
// menu with a DBus menu for bundled apps).  The previous scheme
// keyed a static dict by the item's pointer, which broke as soon as the
// menu was copied.

@implementation DBusMenuActionHandler

+ (void)setupActionForMenuItem:(NSMenuItem *)menuItem
                   serviceName:(NSString *)serviceName
                    objectPath:(NSString *)objectPath
                dbusConnection:(GNUDBusConnection *)dbusConnection
{
    if (!menuItem || !serviceName || !objectPath || !dbusConnection) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: ERROR: Missing required parameters for action setup");
        return;
    }

    [menuItem setTarget:[DBusMenuActionHandler class]];
    [menuItem setAction:@selector(menuItemAction:)];

    // Keeps the item id DBusMenuParser stored; an item set up before (every
    // switch back to a cached menu sets it up again) keeps its details.
    id existing = [menuItem representedObject];
    NSDictionary *represented = MenuDBusItemRepresentedObject(existing, serviceName,
                                                              objectPath, dbusConnection);
    if (represented != existing) {
        [menuItem setRepresentedObject:represented];
    }
    
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Set up action for menu item '%@' (ID=%ld, service=%@, path=%@)", 
          [menuItem title], (long)[menuItem tag], serviceName, objectPath);
    
    // Register global shortcut if we have a key equivalent and swapping is enabled
    if ([DBusMenuShortcutParser shouldRegisterGlobalShortcutForKey:[menuItem keyEquivalent]
                                                         modifiers:[menuItem keyEquivalentModifierMask]]) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Menu item '%@' has shortcut: %@+%lu", 
              [menuItem title], [menuItem keyEquivalent], (unsigned long)[menuItem keyEquivalentModifierMask]);
        
        if ([[X11ShortcutManager sharedManager] shouldSwapCtrlAlt]) {
            NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Registering shortcut for menu item '%@'", [menuItem title]);
            [[X11ShortcutManager sharedManager] registerShortcutForMenuItem:menuItem 
                                                                serviceName:serviceName 
                                                                 objectPath:objectPath 
                                                             dbusConnection:dbusConnection];
        } else {
            NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Shortcut swapping disabled, not registering");
        }
    } else {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Menu item '%@' has no shortcut", [menuItem title]);
    }
}

/* How many of the program's items above menuItem in its menu show the same
   title.  The menus Menu adds to the bar are no items of the program; they
   carry a string of Menu's. */
+ (NSUInteger)occurrenceOfMenuItem:(NSMenuItem *)menuItem inMenu:(NSMenu *)menu
{
    NSUInteger same = 0;
    for (NSMenuItem *item in [menu itemArray]) {
        if (item == menuItem) {
            break;
        }
        if (![item isSeparatorItem] && ![[item representedObject] isKindOfClass:[NSString class]]
            && [[item title] isEqualToString:[menuItem title]]) {
            same++;
        }
    }
    return same;
}

+ (NSArray *)currentLayoutItemForMenuItem:(NSMenuItem *)menuItem
                              serviceName:(NSString *)serviceName
                               objectPath:(NSString *)objectPath
                           dbusConnection:(GNUDBusConnection *)dbusConnection
{
    /* From the top-level menu down to menuItem.  Menu may show the
       program's Quit elsewhere and under another title. */
    NSArray *takenQuit = [[MenuQuitController sharedController] takenQuit];
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableArray *occurrences = [NSMutableArray array];
    NSMenuItem *item = menuItem;
    while (item != nil) {
        NSMenu *menu = MenuQuitProgramMenuOfItem(item, takenQuit);
        NSUInteger occurrence = [self occurrenceOfMenuItem:item inMenu:menu];
        [titles insertObject:MenuQuitProgramTitleOfItem(item, takenQuit) ?: @"" atIndex:0];
        [occurrences insertObject:[NSNumber numberWithUnsignedInteger:occurrence] atIndex:0];
        NSMenu *parent = [menu supermenu];
        NSInteger index = (parent != nil) ? [parent indexOfItemWithSubmenu:menu] : -1;
        item = (index >= 0) ? (NSMenuItem *)[parent itemAtIndex:index] : nil;
    }
    return [DBusMenuLayout currentItemForTitlePath:titles
                                       occurrences:occurrences
                                       fromService:serviceName
                                        objectPath:objectPath
                                        connection:(id<DBusMenuLayoutSource>)dbusConnection];
}

+ (int)currentItemIdForMenuItem:(NSMenuItem *)menuItem
                    serviceName:(NSString *)serviceName
                     objectPath:(NSString *)objectPath
                 dbusConnection:(GNUDBusConnection *)dbusConnection
{
    int remembered = (int)[menuItem tag];
    NSNumber *current = [[self currentLayoutItemForMenuItem:menuItem
                                                serviceName:serviceName
                                                 objectPath:objectPath
                                             dbusConnection:dbusConnection] objectAtIndex:0];
    if (current == nil) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: '%@' not found in the current menu of %@, using id %d",
                    [menuItem title], serviceName, remembered);
        return remembered;
    }
    if ([current intValue] != remembered) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: '%@' was renumbered by %@: %d -> %d",
                    [menuItem title], serviceName, remembered, [current intValue]);
    }
    return [current intValue];
}

+ (void)menuItemAction:(id)sender
{
    MENU_PROFILE_BEGIN(DBusMenuItemAction);
    
    NSMenuItem *menuItem = (NSMenuItem *)sender;

    // Retrieve DBus connection info from the menu item's representedObject.
    NSDictionary *rep = nil;
    id raw = [menuItem representedObject];
    if ([raw isKindOfClass:[NSDictionary class]]) {
        rep = [(NSDictionary *)raw objectForKey:MenuDBusInfoKey];
    }

    NSString *serviceName = [rep objectForKey:@"serviceName"];
    NSString *objectPath = [rep objectForKey:@"objectPath"];
    GNUDBusConnection *dbusConnection = [rep objectForKey:@"dbusConnection"];

    if (!serviceName || !objectPath || !dbusConnection) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: ERROR: Missing DBus info for menu item '%@'", [menuItem title]);
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Service: %@, Path: %@, Connection: %@", serviceName, objectPath, dbusConnection);
        MENU_PROFILE_END(DBusMenuItemAction);
        return;
    }
    
    int menuItemId = [self currentItemIdForMenuItem:menuItem
                                        serviceName:serviceName
                                         objectPath:objectPath
                                     dbusConnection:dbusConnection];
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Triggering action for menu item '%@' (ID=%d, service=%@, path=%@)", 
          [menuItem title], menuItemId, serviceName, objectPath);
    
    // Send Event method call to activate the menu item
    // According to DBusMenu spec, Event method signature is: (isvu)
    // Based on reference implementation: id, eventType, data (variant), timestamp
    
    // Create unsigned int NSNumber explicitly using NSValue approach
    unsigned int timestampValue = 0;
    NSNumber *timestampNumber = [[NSNumber alloc] initWithUnsignedInt:timestampValue];
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Timestamp NSNumber objCType: %s (unsigned int: %s)", 
          [timestampNumber objCType], @encode(unsigned int));
    
    NSArray *arguments = [NSArray arrayWithObjects:
                         [NSNumber numberWithInt:menuItemId],  // menu item ID (int32)
                         @"clicked",                           // event type (string)
                         @"",                                  // event data (variant - empty string as placeholder)
                         timestampNumber,                      // timestamp (uint32 - 0 for current time)
                         nil];
    
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Calling Event method with signature (isvu) and arguments: %@", arguments);
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Argument details:");
    for (NSUInteger i = 0; i < [arguments count]; i++) {
        id arg = [arguments objectAtIndex:i];
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler:   [%lu]: %@ (class: %@)", (unsigned long)i, arg, [arg class]);
    }
    
    id result = [dbusConnection callMethod:@"Event"
                                 onService:serviceName
                                objectPath:objectPath
                                 interface:@"com.canonical.dbusmenu"
                                 arguments:arguments];
    
    if (result) {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Event method call succeeded, result: %@", result);
    } else {
        NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Event method call failed or returned nil");
    }
    
    MENU_PROFILE_END(DBusMenuItemAction);
}

+ (BOOL)shouldSwapCtrlAlt
{
    return [[X11ShortcutManager sharedManager] shouldSwapCtrlAlt];
}

+ (void)setSwapCtrlAlt:(BOOL)swap
{
    [[X11ShortcutManager sharedManager] setSwapCtrlAlt:swap];
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Ctrl/Alt swapping %@", swap ? @"enabled" : @"disabled");
}

+ (void)cleanup
{
    NSDebugLLog(@"gwcomp", @"DBusMenuActionHandler: Performing cleanup...");
    [[X11ShortcutManager sharedManager] cleanup];
}

@end
