/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The current members of the documented status bar interface that the
 * toolkit's headers leave out (STATUS-ITEMS.md in rewrite/Menu describes
 * the interface and the choices made where its documentation is silent).
 * A program imports this next to AppKit and uses NSStatusBar, NSStatusItem
 * and NSStatusBarButton as documented; libStatusBar gives them behavior. */

#ifndef STATUSBAR_STATUSBAR_H
#define STATUSBAR_STATUSBAR_H

#import <AppKit/AppKit.h>
#import <AppKit/NSStatusBar.h>
#import <AppKit/NSStatusItem.h>
#import <AppKit/NSStatusBarButton.h>

/* Only the names are documented; the values only need to be distinct
   bits. */
typedef NS_OPTIONS(NSUInteger, NSStatusItemBehavior) {
    NSStatusItemBehaviorRemovalAllowed = 1 << 1,
    NSStatusItemBehaviorTerminationOnRemoval = 1 << 2,
};

@interface NSStatusItem (StatusBarCurrentMembers)

/* How the item looks and acts: its image, title, target, action and tool
   tip. */
@property (nonatomic, readonly) NSStatusBarButton *button;

/* Shown on the bar; NO also after the person removed the item.  Kept
   under the autosave name. */
@property (nonatomic, getter=isVisible) BOOL visible;

/* What the person may do with the item (none by default). */
@property (nonatomic) NSStatusItemBehavior behavior;

/* The name the item's visibility and place are saved under; nil gives
   back the automatic name. */
@property (nonatomic, copy) NSString *autosaveName;

@end

#endif
