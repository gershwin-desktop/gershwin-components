/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MBMenuNode;

/* Posted right before a dropdown of the bar is shown, every time; the
   object is the node whose items it shows (a DBusMenu source asks its
   program to fill it, Q168). */
extern NSString *const MBDropdownWillOpenNotification;
/* The same once it was closed. */
extern NSString *const MBDropdownDidCloseNotification;

/* The titles on the bar: a horizontal NSMenuView, as the old Menu's
 * AppMenuView, inside the bar's one opaque view.  The bar view paints the
 * background first and every repaint covers the whole bar (MBBarView), so
 * this view draws over the same pixels the old bar's did.  A fresh view is
 * made for every menu shown, since NSMenuView only ever appends cells and
 * keeps observing the menu it was given (Q013). */
@interface MBBarMenuView : NSMenuView
@end

/* Draws the items of a horizontal menu view in the bar where they meet
   dirtyRect, and no background: the bar's one view under them paints that
   for the whole bar (Q095).  The old Menu's titles draw through it too. */
void MBBarDrawMenuItems(NSMenuView *view, NSRect dirtyRect);

/* A menu built afresh from model values, never one used before (Q010):
   items carry their node as representedObject and send action to target
   when chosen.  The system menu's NSMenu is titled "System", the title
   the old Menu gives it. */
NSMenu *MBMenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action);

/* The same for the bar: its titles at once, each dropdown built only when
   it is about to open (one-shot menu panels, Q097). */
NSMenu *MBBarMenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action);

/* Puts the enabled and check states of nodes (the shape of the values
   menu was built from) into menu in place, open dropdowns included
   (Q005, Q127); a dropdown not built yet keeps the values for when it
   is. */
void MBPatchMenuStates(NSMenu *menu, NSArray *nodes);

/* Reads the items of a submenu when it opens, for a submenu whose folder
   or program changes it while the bar stays: given the node of a submenu about to open,
   its items now, or nil to show the node's own (Q444).  Set once at the
   start. */
void MBBarSetChildrenReader(NSArray *(^reader)(MBMenuNode *node));
