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
    END_SET("MenuPowerKey");
    [pool release];
    return 0;
}
