/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBBarController.h"

/* The status items host (STATUS-ITEMS.md): shows the items of
 * [NSStatusBar systemStatusBar] (libStatusBar) at the bar's right end, in
 * the order their autosave names keep, the leftmost folded into one
 * overflow item when the bar is full (Q374).  The built-in items are
 * bundles from the StatusItems folders whose principal class makes its
 * item like any program would; nothing else of the host is theirs.
 *
 * Items are drawn as the theme draws the bar's titles: the strip is a
 * horizontal menu view of its own, rebuilt (never edited in place, Q013)
 * when an item changes and no menu of it is open (Q378).  An item's menu
 * hangs off its strip entry only while the strip shows it, and is taken
 * off, its supermenu cleared, before the strip is built again (Q372).
 *
 * The right button opens an item's menu as the left one does; an item
 * that asked for the right (without a menu) or the other button
 * (-sendActionOn:) gets its action for them too; an item whose target
 * answers -statusItem:scrollWheel: gets the wheel turned over it (the
 * tray's items, MBTrayHost). */
@interface MBStatusItemsHost : NSObject

- (instancetype)initWithBar:(MBBarController *)bar;

/* Moves the menu extras' settings of earlier releases over once, then
   loads the bundles
   of the StatusItems folders (System, Local, User; the first of one
   identifier wins, Q383) whose item is to be shown.  The Menu preference
   pane's notification (Q377) applies its choice and searches the folders
   again (Q382); Command-drag moves an item or takes it off the bar. */
- (void)loadBundles;

/* The defaults domain earlier releases kept the menu extras' settings in
   (Menu's own), which -loadBundles moves over once (tests name another). */
@property (nonatomic, copy) NSString *oldSettingsDomain;

/* Loads one bundle and makes its principal class; returns whether it was
   loaded.  Loaded code that throws cannot take Menu down (Q364). */
- (BOOL)loadBundleAtPath:(NSString *)path;

/* Told when a menu of the strip starts (YES) or stops (NO) tracking, so
   the keyboard follows it as for the titles. */
@property (nonatomic, copy) void (^trackingChanged)(BOOL began);

/* Lays the strip out now rather than on the next run loop pass. */
- (void)layoutNow;

/* The strip at the bar's right end. */
@property (nonatomic, readonly) NSView<MBBarTrailingView> *strip;

/* What the inspector reports, one dictionary per item, left to right:
   identifier, title, width, hidden. */
- (NSArray *)inspectorItems;

@end
