/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the built-in status items share: a refresh that runs only while
 * the item is shown (ARCHITECTURE "Timers": Status item refresh), their
 * images and strings from the bundle's own resources, the item with a
 * menu filled as it opens, their widths and menu lines, and the
 * last item of a menu that opens the item's preference pane.  Only the
 * documented status bar interface is used, so a program could do the
 * same.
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

@property (nonatomic, readonly) NSTimeInterval interval;

@end

/* The image <name> of the bundle that holds class, kept once loaded; nil
   when the bundle has none or name is nil. */
NSImage *StatusItemImage(Class owner, NSString *name);

/* "Open <label> Preferences...", which starts System Preferences on the
   pane (its bundle name). */
NSMenuItem *StatusItemPreferencesItem(NSString *pane, NSString *label);

/* The item, with a menu its owner fills each time it opens: the owner's
   -fillMenu: gets it emptied, once per opening (the toolkit asks again
   while it is filled).  Its lines say themselves whether they are
   enabled, rather than the toolkit guessing it from their actions.  nil
   without a status bar. */
NSStatusItem *StatusItemMake(id owner, NSString *menuTitle);

/* Shows the title and the image as wide as every built-in item: the text
   of sample (the title when nil), the padding and the image, so a figure
   that changes does not move the items left of it.  Nothing
   changes when the item shows them already; with neither it takes no
   room. */
void StatusItemShow(NSStatusItem *item, NSString *title, NSImage *image, NSString *sample);

/* Adds a line to menu: with an action it acts on target, without one it
   only informs. */
NSMenuItem *StatusItemAddLine(NSMenu *menu, NSString *title, SEL action, id target);

/* A string of the bundle's own Localizable.strings (STRINGS = yes in
   Shared.make makes NSLocalizedString read them). */
NSString *StatusItemLocalizedString(NSString *key);

/* Opens a web page in the person's browser; returns at once. */
void StatusItemOpenURL(NSURL *url);

@interface NSObject (StatusItemMenu)
- (void)fillMenu:(NSMenu *)menu;
@end
