/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The hardware power key: a short press asks whether to shut down, holding
 * it shuts down without asking.  Presses come from the input device and
 * from X, often both for the same press, so a press while the key is
 * already down changes nothing. */

typedef NS_ENUM(NSInteger, MenuPowerKeyPhase) {
    MenuPowerKeyUp,
    /* Down, not yet for long. */
    MenuPowerKeyHeld,
    /* Down for long: the shutdown has started. */
    MenuPowerKeyHeldLong,
};

typedef NS_ENUM(NSInteger, MenuPowerKeyEvent) {
    MenuPowerKeyPressed,
    MenuPowerKeyReleased,
    /* The key has been down for MenuPowerKeyLongPress seconds. */
    MenuPowerKeyHeldLongEnough,
};

typedef NS_ENUM(NSInteger, MenuPowerKeyAction) {
    MenuPowerKeyDoNothing,
    /* Start timing the press. */
    MenuPowerKeyStartTiming,
    /* Stop timing and ask whether to shut down. */
    MenuPowerKeyAskToShutDown,
    MenuPowerKeyShutDown,
};

extern const NSTimeInterval MenuPowerKeyLongPress;

/* Moves *phase on event and says what to do. */
MenuPowerKeyAction MenuPowerKeyStep(MenuPowerKeyPhase *phase, MenuPowerKeyEvent event);

/* Whether the key bitmap of a "B: KEY=" line of /proc/bus/input/devices
 * (the text after "KEY=") has KEY_POWER.  The kernel prints the bitmap as
 * words of its long size, the highest word first and leading zero words
 * left out, so the word holding a key is counted from the right. */
BOOL MenuPowerKeyBitmapHasPowerKey(const char *bitmap);
