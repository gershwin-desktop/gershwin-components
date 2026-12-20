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
    NSMutableArray *_items;
    NSMutableDictionary *_enabledMap;
    NSTableView *_tableView;
    NSButton *_blinkCheckbox;
}

- (NSView *)createMainView;
- (void)refreshItems;

/* The status item bundles installed in the directories, earlier
   directories winning for an identifier, each an {identifier, name,
   priority} dictionary, highest priority first and then by name. */
+ (NSArray *)itemsInDirectories:(NSArray *)directories;

/* Whether each item is shown (identifier -> YES or NO) by the
   "StatusItem Visible <identifier>" keys of Menu's domain; an item
   without one is shown. */
+ (NSDictionary *)shownMapForDomain:(NSDictionary *)domain items:(NSArray *)items;

/* Menu's defaults domain with the item's visibility key set to shown;
   Menu's other settings are kept. */
+ (NSDictionary *)menuDomain:(NSDictionary *)domain
                    withItem:(NSString *)identifier
                       shown:(BOOL)shown;

@end
