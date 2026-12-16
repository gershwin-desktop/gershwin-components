/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The pure rules of the status items host: their order on the bar, what
 * folds away when the bar is full, the one-time move of the old menu
 * extras' settings to the status items' keys, and the session's own
 * choice of items.  No AppKit: tested headless (t_StatusItemsLayout). */

#import <Foundation/Foundation.h>

/* Left to right.  names are the items' saved names, oldest first; saved
   their saved places by name.  An item without a place gets one left of
   every other (a new item appears at the left end, the newest leftmost);
   those places are put in *newPlaces (by name) for the host to save, so
   the order stays the same at the next start. */
NSArray *MBStatusItemsOrder(NSArray *names, NSDictionary *saved, NSDictionary **newPlaces);

/* How many of the items, from the left, fold into the overflow item when
   the bar is barWidth wide, its titles are titleWidths wide and the items
   itemWidths (left to right).  The titles keep their room; the items next
   to them go first (Q072, Q374). */
NSUInteger MBStatusItemsFoldCount(CGFloat barWidth, CGFloat edgeMargin, NSArray *titleWidths,
                                  NSArray *itemWidths, CGFloat overflowWidth);

/* The saved name of the status item that replaces the menu extra of this
   bundle identifier: "menuextra" in it becomes "statusitem". */
NSString *MBStatusItemNameForExtra(NSString *extraIdentifier);

/* The status items' keys to write from the old menu extras' keys of
   oldDomain (GSMenuExtraOrder, GSMenuExtraEnabled), once: the old order
   gives the places; the old enabled list the visibility of the installed
   items (names), where an empty list means none shown (Q368) and one that
   names no installed item is ignored (Q371).  Empty when there is nothing
   to move. */
NSDictionary *MBStatusItemsMigratedKeys(NSDictionary *oldDomain, NSArray *installed);

/* Whether this session shows the item: a GSMenuExtraEnabled list given on
   the command line (the A/B suite gives an empty one) limits the items
   for this run only, without changing what is saved.  An item made by a
   bundle is named after the bundle ("<name>" or "<name> Item-n"). */
BOOL MBStatusItemShownInSession(NSString *name, NSArray *sessionList);

/* Where a dragged item lands: the number of the other shown items whose
   middle (centers, left to right) lies left of x. */
NSUInteger MBStatusItemsDropSlot(NSArray *centers, CGFloat x);

/* Whether a drag ended off the bar: the pointer more than a bar's
   thickness below it (y in the bar window, 0 at its bottom). */
BOOL MBStatusItemsDraggedOff(CGFloat y, CGFloat thickness);

/* The order of every item (order, hidden ones too, left to right) after
   the person dropped dragged right before the item named before, or,
   when before is nil, right after the one named after (nil too: the
   order stays). */
NSArray *MBStatusItemsMoved(NSArray *order, NSString *dragged, NSString *before, NSString *after);

/* The old menu extras' enabled list once the person removed the item
   named removed: the pane still reads and writes that list, so it shows
   the item unticked.  saved is the list as saved (nil when never saved,
   then the installed items stand for it). */
NSArray *MBStatusItemsEnabledWithout(id saved, NSArray *installed, NSString *removed);

/* The share of a slide still to go after t seconds: a damped spring that
   overshoots once and is at rest after about 0.45 s (Q386). */
CGFloat MBStatusItemsSlideRemaining(NSTimeInterval t);

/* How long a slide runs. */
extern const NSTimeInterval MBStatusItemsSlideDuration;
