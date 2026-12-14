/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@interface MenuControllerPrefPane : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
    NSView *_mainView;
    NSMutableArray *_extras;
    NSMutableDictionary *_enabledMap;
    NSTableView *_tableView;
    NSButton *_blinkCheckbox;
}

- (NSView *)createMainView;
- (void)refreshExtras;

/* The menu extras installed in the directories, earlier directories
   winning for an identifier, each a {identifier, name, priority}
   dictionary, highest priority first and then by name. */
+ (NSArray *)extrasInDirectories:(NSArray *)directories;

/* Which extras are on (identifier -> YES) for the GSMenuExtraEnabled list
   Menu saved; every extra when none was ever saved. */
+ (NSDictionary *)enabledMapForSaved:(id)saved extras:(NSArray *)extras;

/* Menu's defaults domain with the pane's two keys, the enabled extras and
   their order, set to enabled; Menu's other settings are kept. */
+ (NSDictionary *)menuDomain:(NSDictionary *)domain withEnabled:(NSArray *)enabled;

@end
