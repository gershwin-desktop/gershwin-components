/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MBDBus;

/* The freedesktop tray (PLAN "Status items" part 5): the items GTK, Qt
 * and Electron programs offer over D-Bus (StatusNotifierItem) shown as
 * status items of [NSStatusBar systemStatusBar], so the status items host
 * places, orders and keeps them like Menu's own.
 *
 * Menu provides the watcher (org.kde.StatusNotifierWatcher) and is its
 * host; when another program provides the watcher already, Menu is a host
 * of that one instead, and takes the name over when it goes.  Each item is
 * read once (GetAll) and again only when it says something changed (its
 * New... signals); a Passive item is not shown; an item whose program
 * leaves the bus goes (NameOwnerChanged).  Its menu is read with DBusMenu
 * when it is registered and when it changes, and shown under the item on
 * a click.  Nothing is polled and no timer runs: everything comes on the
 * main run loop with the bus. */
@interface MBTrayHost : NSObject

- (instancetype)initWithBus:(MBDBus *)bus;

/* Asks for the watcher name and the host name and follows the bus. */
- (void)start;

/* Whether Menu provides the watcher now (NO: a host of another one). */
@property (nonatomic, readonly) BOOL ownsWatcher;

/* The status items shown for tray items now, in registration order. */
- (NSArray *)statusItems;

/* A click with that button (MBTrayButton) on the item, at x, y in root
   window coordinates: opens its menu or calls the item. */
- (void)click:(NSStatusItem *)item button:(NSInteger)button x:(int)x y:(int)y;

/* A turn of the scroll wheel on the item: Scroll(delta, orientation). */
- (void)scroll:(NSStatusItem *)item delta:(int)delta horizontal:(BOOL)horizontal;

@end
