/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuPowerKey.h"

const NSTimeInterval MenuPowerKeyLongPress = 5.0;

MenuPowerKeyAction MenuPowerKeyStep(MenuPowerKeyPhase *phase, MenuPowerKeyEvent event)
{
    switch (event) {
    case MenuPowerKeyPressed:
        if (*phase == MenuPowerKeyUp) {
            *phase = MenuPowerKeyHeld;
            return MenuPowerKeyStartTiming;
        }
        return MenuPowerKeyDoNothing;
    case MenuPowerKeyReleased:
        if (*phase == MenuPowerKeyHeld) {
            *phase = MenuPowerKeyUp;
            return MenuPowerKeyAskToShutDown;
        }
        *phase = MenuPowerKeyUp;
        return MenuPowerKeyDoNothing;
    case MenuPowerKeyHeldLongEnough:
        if (*phase == MenuPowerKeyHeld) {
            *phase = MenuPowerKeyHeldLong;
            return MenuPowerKeyShutDown;
        }
        return MenuPowerKeyDoNothing;
    }
    return MenuPowerKeyDoNothing;
}
