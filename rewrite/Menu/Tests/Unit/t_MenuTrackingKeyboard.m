/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Port of the old Menu's t_MenuTrackingKeyboard: while a bar menu is open
   Menu holds the keyboard and hands the menu only the keys the theme's
   menu tracking acts on; every other key is swallowed, so it neither
   reaches the program behind the menu nor ends up in Menu's own queue
   (Q240).  MBTrackingCharacterForKey decides that; headless. */

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#import "Testing.h"
#import "MBXGrabs.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MBTrackingCharacterForKey")

    PASS(MBTrackingCharacterForKey(XK_Escape, 0) == 0x1B, "Escape closes the menu");
    PASS(MBTrackingCharacterForKey(XK_Return, 0) == '\r'
         && MBTrackingCharacterForKey(XK_KP_Enter, 0) == '\r',
         "Return and keypad Enter choose the highlighted item");
    PASS(MBTrackingCharacterForKey(XK_space, 0) == ' ', "Space chooses the highlighted item");
    PASS(MBTrackingCharacterForKey(XK_Up, 0) == NSUpArrowFunctionKey
         && MBTrackingCharacterForKey(XK_Down, 0) == NSDownArrowFunctionKey
         && MBTrackingCharacterForKey(XK_Left, 0) == NSLeftArrowFunctionKey
         && MBTrackingCharacterForKey(XK_Right, 0) == NSRightArrowFunctionKey,
         "the arrow keys move through the menus");
    PASS(MBTrackingCharacterForKey(XK_KP_Up, 0) == NSUpArrowFunctionKey
         && MBTrackingCharacterForKey(XK_KP_Down, 0) == NSDownArrowFunctionKey
         && MBTrackingCharacterForKey(XK_KP_Left, 0) == NSLeftArrowFunctionKey
         && MBTrackingCharacterForKey(XK_KP_Right, 0) == NSRightArrowFunctionKey,
         "the keypad arrows move through the menus too");
    PASS(MBTrackingCharacterForKey(XK_Down, ShiftMask | LockMask | Mod2Mask) == NSDownArrowFunctionKey,
         "Shift, Caps Lock and Num Lock do not keep an arrow from the menu");
    PASS(MBTrackingCharacterForKey(XK_z, 0) == 0 && MBTrackingCharacterForKey(XK_a, ShiftMask) == 0
         && MBTrackingCharacterForKey(XK_BackSpace, 0) == 0,
         "typing while a menu is open is swallowed");
    PASS(MBTrackingCharacterForKey(XK_Escape, ControlMask) == 0
         && MBTrackingCharacterForKey(XK_Return, Mod1Mask) == 0,
         "keys with Control or Command are swallowed, not taken as menu keys");

    END_SET("MBTrackingCharacterForKey")
    [pool release];
    return 0;
}
