/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The side of libStatusBar that only the program showing the bar uses
 * (Menu): which items exist, when they change, and what the person did
 * with them.  Programs that make status items never need this. */

#ifndef STATUSBAR_STATUSBARHOST_H
#define STATUSBAR_STATUSBARHOST_H

#import "StatusBar.h"

/* Posted on the main thread whenever an item was added, removed or
   changed how it looks or acts; the object is the bar.  Changes are not
   coalesced here: the host lays the bar out once per run loop pass. */
extern NSString *const SBStatusBarDidChangeNotification;

/* Posted when a program asks for a menu under its item
   (-popUpStatusItemMenu:); the object is the item, the user info holds the
   menu under SBStatusItemMenuKey. */
extern NSString *const SBStatusItemPopUpMenuNotification;
extern NSString *const SBStatusItemMenuKey;

/* The defaults keys an item is saved under: the key prefix followed by
   its autosave name. */
extern NSString *const SBStatusItemVisibleKeyPrefix;
extern NSString *const SBStatusItemPositionKeyPrefix;

/* The bar's items, oldest first. */
NSArray *SBStatusBarItems(NSStatusBar *bar);

/* Items made while a scope is set are named after it automatically
   (the scope, then "<scope> Item-2" and on), so a host that loads several
   bundles keeps each bundle's items apart; nil goes back to the program's
   own count ("Item-1", "Item-2", ...).  Setting a scope starts its count
   again. */
void SBStatusBarSetNameScope(NSString *scope);

/* The name the item is saved under: its autosave name or the automatic
   one. */
NSString *SBStatusItemSavedName(NSStatusItem *item);

/* The item's saved place among the items, or nil before it has one. */
NSNumber *SBStatusItemSavedPosition(NSStatusItem *item);

/* Saves the item's place, together with its visibility (Q384). */
void SBStatusItemSavePosition(NSStatusItem *item, NSInteger position);

/* The width the item asks for: its length, the bar's thickness for a
   square item, -1 for one as long as its contents need; 0 for any other
   negative value (Q365). */
CGFloat SBStatusItemRequestedWidth(NSStatusItem *item);

/* A click on the item without a menu: sends the button's action, or its
   double action on a second click when one is set.  Returns whether a
   message was sent. */
BOOL SBStatusItemSendAction(NSStatusItem *item, NSInteger clickCount);

/* Whether the item asked for its action on mouse down rather than up
   (-sendActionOn:). */
BOOL SBStatusItemActsOnMouseDown(NSStatusItem *item);

/* Hides the item for this run only (YES) or ends that (NO): `visible`
   reads NO meanwhile, observers are told, and nothing is saved, so the
   item's saved visibility is what it was.  For a host told on its command
   line to leave items out. */
void SBStatusItemHideForSession(NSStatusItem *item, BOOL hidden);

/* The person took the item off the bar.  Allowed only with
   NSStatusItemBehaviorRemovalAllowed: then the item becomes invisible
   (and saved so), and with NSStatusItemBehaviorTerminationOnRemoval the
   program is asked to quit.  Returns whether it was removed. */
BOOL SBStatusItemRemoveByUser(NSStatusItem *item);

#endif
