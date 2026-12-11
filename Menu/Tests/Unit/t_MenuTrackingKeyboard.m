/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* While a menu of the bar is open Menu holds the keyboard and hands the
   menu only the keys the theme's menu tracking acts on; every other key is
   swallowed, so it neither reaches the app behind the menu nor ends up in
   Menu's own queue.  MenuTrackingCharacterForKey decides that; headless. */

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#import <X11/Xlib.h>
#import <X11/keysym.h>
#import "Testing.h"
#import "MenuTrackingKeyboard.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuTrackingKeyboard");

    PASS(MenuTrackingCharacterForKey(XK_Escape, 0) == 0x1B,
         "Escape closes the menu");
    PASS(MenuTrackingCharacterForKey(XK_Return, 0) == '\r'
         && MenuTrackingCharacterForKey(XK_KP_Enter, 0) == '\r',
         "Return and keypad Enter choose the highlighted item");
    PASS(MenuTrackingCharacterForKey(XK_space, 0) == ' ',
         "Space chooses the highlighted item");
    PASS(MenuTrackingCharacterForKey(XK_Up, 0) == NSUpArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_Down, 0) == NSDownArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_Left, 0) == NSLeftArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_Right, 0) == NSRightArrowFunctionKey,
         "the arrow keys move through the menus");
    PASS(MenuTrackingCharacterForKey(XK_KP_Up, 0) == NSUpArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_KP_Down, 0) == NSDownArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_KP_Left, 0) == NSLeftArrowFunctionKey
         && MenuTrackingCharacterForKey(XK_KP_Right, 0) == NSRightArrowFunctionKey,
         "the keypad arrows move through the menus too");
    PASS(MenuTrackingCharacterForKey(XK_Down, ShiftMask | LockMask | Mod2Mask) == NSDownArrowFunctionKey,
         "Shift, Caps Lock and Num Lock do not keep an arrow from the menu");
    PASS(MenuTrackingCharacterForKey(XK_z, 0) == 0
         && MenuTrackingCharacterForKey(XK_a, ShiftMask) == 0
         && MenuTrackingCharacterForKey(XK_BackSpace, 0) == 0,
         "typing while a menu is open is swallowed");
    PASS(MenuTrackingCharacterForKey(XK_Escape, ControlMask) == 0
         && MenuTrackingCharacterForKey(XK_Return, Mod1Mask) == 0,
         "keys with Control or Command are swallowed, not taken as menu keys");

    END_SET("MenuTrackingKeyboard");
    [pool release];
    return 0;
}
