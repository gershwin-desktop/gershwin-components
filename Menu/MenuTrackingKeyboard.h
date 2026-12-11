/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The keyboard while a menu of the menu bar is open.
 *
 * Menu's windows never take the keyboard: the frontmost application keeps
 * the X input focus and stays the active window while the user browses the
 * menu bar.  So the keys went to the application behind the open menu:
 * Escape did not close the menu, the arrow keys did not move through it, and
 * typing changed the document underneath it.  While a menu is open, Menu
 * grabs the keyboard on a connection of its own.  An active grab leaves the
 * focus where it is (the window manager ignores the grab's focus events, and
 * the application keeps its key window), so after the menu closes the keys
 * go to the application again.
 *
 * GNUstep's X backend drops key presses while Menu has no key window, which
 * it never has, so the keys are read here and handed to the menu tracking as
 * key events; the theme's menu tracking moves through the menus with the
 * arrow keys, chooses with Return and closes with Escape, as it does in any
 * application. */

/* The character a key press is handed to the open menu as, or 0 for a key
 * that is swallowed: neither the menu nor the application behind it sees
 * it.  Keys pressed with Control or Command are swallowed too. */
unichar MenuTrackingCharacterForKey(unsigned long keysym, unsigned int modifierState);

@interface MenuTrackingKeyboard : NSObject

+ (instancetype)sharedKeyboard;

/* Grabs the keyboard for an open menu.  Idempotent. */
- (void)beginTracking;

/* Gives the keyboard back.  Idempotent; called when the menu closes and
 * before a chosen item's action runs, which may open a window that needs
 * the keyboard. */
- (void)endTracking;

@end
