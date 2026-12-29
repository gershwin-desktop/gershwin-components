/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The keyboard while a bar menu is open, on the main thread (Q240, Q241).
 * Menu's windows never take the keyboard: the program in front keeps the X
 * input focus, so its keys would go to the program behind the open menu,
 * and libs-back drops key presses for a program without a key window
 * anyway.  So while a menu is open the X thread holds the keyboard
 * (MBXGrabs) and hands the menu keys here, which go to the menu as key
 * events; the theme's menu tracking moves, chooses and closes with them.
 * Letting go of the grab gives the keyboard back, the focus never moved. */
@interface MBMenuKeyboard : NSObject

/* grab asks the X thread to take (YES) or let go of (NO) the keyboard. */
- (instancetype)initWithGrab:(void (^)(BOOL take))grab;

/* The menu the bar shows, to find the item Return is meant for. */
@property (nonatomic, copy) NSMenu *(^barMenu)(void);

/* A bar menu began tracking: the keyboard is taken. */
- (void)beginTracking;

/* Tracking ended, or a chosen item's action is about to run (it may open
   a window that needs the keyboard): the keyboard is given back. */
- (void)endTracking;

/* A key the X thread read while it held the keyboard. */
- (void)deliverCharacter:(unichar)character keycode:(unsigned int)keycode;

@end
