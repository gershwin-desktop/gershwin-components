/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The Menu Items folder: whatever the user puts into ~/Library/Menu Items
 * (documents, folders, applications, or links to any of them) is listed in
 * the system menu and opens when chosen, so a disk, a folder or a document
 * used every day is one click away.  A folder becomes a submenu of its
 * contents.  Foundation only, so the reading is tested without X. */

/* Keys of an entry. */
extern NSString *const MenuItemsTitleKey;     /* NSString, what the menu says */
extern NSString *const MenuItemsPathKey;      /* NSString, what opens */
extern NSString *const MenuItemsChildrenKey;  /* NSArray, folders only */

/* ~/Library/Menu Items */
NSString *MenuItemsFolderPath(void);

/* The entries of the folder, sorted the way the user reads them (case
   and digits as people count them), hidden files left out.  A folder,
   followed through a link, gets its contents as children down to
   maxDepth levels; deeper folders and application or other bundles are
   plain entries.  A link that leads nowhere is left out.  Nil when the
   folder does not exist. */
NSArray *MenuItemsFolderScan(NSString *folder, NSUInteger maxDepth);

/* The folders a change in which changes the scan: the folder itself and
   every folder listed in it with children, by modification date. */
NSDictionary *MenuItemsFolderStamps(NSString *folder, NSArray *entries);
