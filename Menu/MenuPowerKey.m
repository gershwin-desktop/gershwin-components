/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuPowerKey.h"

#include <stdlib.h>
#include <string.h>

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

BOOL MenuPowerKeyBitmapHasPowerKey(const char *bitmap)
{
    enum { KeyPower = 116, BitsPerWord = sizeof(unsigned long) * 8, MaxWords = 32 };
    unsigned long words[MaxWords];
    int count = 0;
    const char *p = bitmap;
    while (count < MaxWords) {
        char *end = NULL;
        unsigned long word = strtoul(p, &end, 16);
        if (end == p) {
            break;
        }
        words[count++] = word;
        p = end;
    }
    int index = KeyPower / BitsPerWord;
    if (index >= count) {
        return NO;
    }
    return (words[count - 1 - index] >> (KeyPower % BitsPerWord)) & 1UL ? YES : NO;
}
