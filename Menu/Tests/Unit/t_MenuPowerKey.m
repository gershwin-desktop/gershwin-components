/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The power key: a short press asks, holding it shuts down; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuPowerKey.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuPowerKey");
    {
        MenuPowerKeyPhase p = MenuPowerKeyUp;
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyPressed) == MenuPowerKeyStartTiming && p == MenuPowerKeyHeld,
             "a press starts timing");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyPressed) == MenuPowerKeyDoNothing && p == MenuPowerKeyHeld,
             "the same press reported again by X changes nothing");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyReleased) == MenuPowerKeyAskToShutDown && p == MenuPowerKeyUp,
             "a short press asks whether to shut down");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyReleased) == MenuPowerKeyDoNothing && p == MenuPowerKeyUp,
             "the same release reported again does not ask twice");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyHeldLongEnough) == MenuPowerKeyDoNothing,
             "a timer that ends after the release does nothing");

        MenuPowerKeyStep(&p, MenuPowerKeyPressed);
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyHeldLongEnough) == MenuPowerKeyShutDown
                 && p == MenuPowerKeyHeldLong,
             "holding the key shuts down without asking");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyPressed) == MenuPowerKeyDoNothing
                 && MenuPowerKeyStep(&p, MenuPowerKeyHeldLongEnough) == MenuPowerKeyDoNothing,
             "once shutting down, nothing starts it again");
        PASS(MenuPowerKeyStep(&p, MenuPowerKeyReleased) == MenuPowerKeyDoNothing && p == MenuPowerKeyUp,
             "the release after a long press does not ask");
        PASS(MenuPowerKeyLongPress == 5.0, "a long press is five seconds");
    }
    {
        /* Lines as /proc/bus/input/devices prints them (64-bit words,
           highest first). */
        PASS(MenuPowerKeyBitmapHasPowerKey("10000000000000 0\n"),
             "the plain power button (KEY=10000000000000 0) has the power key");
        PASS(!MenuPowerKeyBitmapHasPowerKey("0 10000000000000 0 0\n"),
             "a device with key 180, not 116, is not taken for the power key");
        PASS(MenuPowerKeyBitmapHasPowerKey(
                 "1 0 0 0 0 0 0 0 0 10000000000000 0\n"),
             "a keyboard's long bitmap of eleven words is read from the right");
        PASS(!MenuPowerKeyBitmapHasPowerKey("3\n") && !MenuPowerKeyBitmapHasPowerKey(""),
             "a bitmap of one word or none has no power key");
        PASS(MenuPowerKeyBitmapHasPowerKey("402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe\n"),
             "a typical keyboard with the power key has it");
    }
    END_SET("MenuPowerKey");
    [pool release];
    return 0;
}
