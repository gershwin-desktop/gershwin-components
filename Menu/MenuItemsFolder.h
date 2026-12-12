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
extern NSString *const MenuItemsFolderKey;    /* @YES for a folder shown as
                                                 a submenu, read or not */

/* ~/Library/Menu Items */
NSString *MenuItemsFolderPath(void);

/* Creates the folder when it is missing and the Library folder it goes in
   exists and is writable, so the user finds where to put things; never
   creates Library itself.  YES when the folder is there afterwards. */
BOOL MenuItemsFolderCreateIfPossible(NSString *folder);

/* The entries of the folder, sorted the way the user reads them (case
   and digits as people count them), hidden files left out.  A folder,
   followed through a link, is marked MenuItemsFolderKey and gets its
   contents as children down to maxDepth levels (0 reads only this
   folder, for submenus read when they open); application and other
   bundles are plain entries.  A link that leads nowhere is left out.
   Nil when the folder does not exist. */
NSArray *MenuItemsFolderScan(NSString *folder, NSUInteger maxDepth);
