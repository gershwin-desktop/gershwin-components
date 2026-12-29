/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The X system tray (freedesktop System Tray protocol over XEmbed): the
 * icons that programs without a D-Bus tray dock into the bar, Wine's
 * among them.  Each docked icon is a status item of
 * [NSStatusBar systemStatusBar] whose view holds the program's icon
 * window, so the status items host places, orders, saves and folds it
 * like any other item: a new icon appears at the left end of the items,
 * which is the tray's area.
 *
 * The tray owns _NET_SYSTEM_TRAY_S<screen> on an X connection of its own,
 * read on the main run loop (no thread and no timer).  A docked window is
 * reparented into a socket window of the tray's, which the item's view
 * keeps over its square in the bar's window whenever the bar draws there,
 * with the bar's pixels as its background, so an icon drawn on its
 * parent's background looks part of the bar.  Clicks reach the program
 * directly; choosing the item from the overflow menu sends it a click.
 * A program that hides its icon (_XEMBED_INFO) takes no room; one that
 * ends, or takes its window back, leaves the bar.  When another tray takes
 * the selection, or Menu quits, the icons are given back to the root
 * window, and the save set does that when Menu cannot. */
@interface MBXEmbedTray : NSObject

/* The main run loop modes in which the X connection is read (default:
   the default mode); set before start. */
@property (nonatomic, copy) NSArray *runLoopModes;

/* Opens the connection (DISPLAY), takes the selection and tells the
   clients (MANAGER).  NO without a display or when the selection could
   not be taken. */
- (BOOL)start;

/* Gives every icon back, gives up the selection and closes the
   connection. */
- (void)stop;

/* Whether the tray owns the selection now. */
@property (nonatomic, readonly) BOOL ownsSelection;

/* The status items of the docked icons, oldest first. */
- (NSArray *)statusItems;

/* The icon window docked as that item, 0 for none (the tests). */
- (unsigned long)clientWindowOf:(NSStatusItem *)item;

/* The socket the icon window sits in, 0 for none (the tests). */
- (unsigned long)socketWindowOf:(NSStatusItem *)item;

/* Reads what the connection has queued now rather than when the run
   loop next looks (the tests). */
- (void)readEvents;

@end
