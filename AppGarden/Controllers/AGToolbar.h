/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The toolbar of the main window and the identifiers of its items. The
   window controller makes the controls and keeps them, since it drives
   them (the back arrow follows the page stack, the search field filters
   the grid); this object only puts them into the toolbar, which the theme
   then draws like every other window's toolbar. */

extern NSString *const AGToolbarIdentifier;
extern NSString *const AGToolbarBackItemIdentifier;
extern NSString *const AGToolbarSearchItemIdentifier;

@interface AGToolbar : NSObject <NSToolbarDelegate>

@property (nonatomic, readonly) NSToolbar *toolbar;

- (instancetype)initWithBackButton:(NSButton *)backButton
                       searchField:(NSTextField *)searchField;

/* The back arrow at the left, the search field at the right. */
+ (NSArray<NSString *> *)defaultItemIdentifiers;

@end
