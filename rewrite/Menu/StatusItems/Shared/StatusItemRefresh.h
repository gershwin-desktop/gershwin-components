/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the built-in status items share: a refresh that runs only while
 * the item is shown (ARCHITECTURE "Timers": Status item refresh), their
 * images from the bundle's own resources, and the last item of a menu
 * that opens the item's preference pane.  Only the documented status bar
 * interface is used, so a program could do the same.
 *
 * Every bundle compiles its own copy (Shared.make): the names below carry
 * the bundle's name there, so two copies never meet in the one class
 * table of the process that loads them. */

#import <AppKit/AppKit.h>
#import "StatusBar.h"

@interface StatusItemRefresh : NSObject

/* Calls action at once and then every interval seconds (at least one)
   while item is visible; hiding the item stops it, showing it again
   starts it with a call at once.  The action is given a weak owner by
   its caller, so nothing keeps the item's owner alive. */
- (instancetype)initWithItem:(NSStatusItem *)item
                    interval:(NSTimeInterval)interval
                      action:(void (^)(void))action;

/* Stops for good; also done when the refresh goes away. */
- (void)stop;

@end

/* The image <name> of the bundle that holds class, kept once loaded; nil
   when the bundle has none. */
NSImage *StatusItemImage(Class owner, NSString *name);

/* "Open <label> Preferences...", which starts System Preferences on the
   pane (its bundle name). */
NSMenuItem *StatusItemPreferencesItem(NSString *pane, NSString *label);
