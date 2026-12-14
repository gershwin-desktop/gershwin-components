/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDPKeys.h"

/* evdev keycodes are the Linux key numbers plus 8, and the Linux numbers
 * of the main block (Escape 1 to keypad period 83, the ISO key next to
 * left Shift 86, F11 87, F12 88) are the set 1 scancodes themselves. */
static const unsigned int kEvdevOffset = 8;

/* The keys outside that range: Linux numbers 96 to 127 and the media keys,
 * as X keycodes, with their extended scancodes. */
static const struct {
    unsigned int keycode;
    uint32_t scancode;
} kExtendedKeys[] = {
    { 104, RDPKeyExtended | 0x1C },  /* keypad Enter */
    { 105, RDPKeyExtended | 0x1D },  /* right Control */
    { 106, RDPKeyExtended | 0x35 },  /* keypad slash */
    { 107, RDPKeyExtended | 0x37 },  /* Print Screen */
    { 108, RDPKeyExtended | 0x38 },  /* right Alt, AltGr */
    { 110, RDPKeyExtended | 0x47 },  /* Home */
    { 111, RDPKeyExtended | 0x48 },  /* Up */
    { 112, RDPKeyExtended | 0x49 },  /* Page Up */
    { 113, RDPKeyExtended | 0x4B },  /* Left */
    { 114, RDPKeyExtended | 0x4D },  /* Right */
    { 115, RDPKeyExtended | 0x4F },  /* End */
    { 116, RDPKeyExtended | 0x50 },  /* Down */
    { 117, RDPKeyExtended | 0x51 },  /* Page Down */
    { 118, RDPKeyExtended | 0x52 },  /* Insert */
    { 119, RDPKeyExtended | 0x53 },  /* Delete */
    { 121, RDPKeyExtended | 0x20 },  /* Mute */
    { 122, RDPKeyExtended | 0x2E },  /* Volume Down */
    { 123, RDPKeyExtended | 0x30 },  /* Volume Up */
    { 133, RDPKeyExtended | 0x5B },  /* left Windows key */
    { 134, RDPKeyExtended | 0x5C },  /* right Windows key */
    { 135, RDPKeyExtended | 0x5D },  /* Menu */
};

uint32_t RDPScancodeForKeycode(unsigned int keycode)
{
    if (keycode >= 1 + kEvdevOffset && keycode <= 83 + kEvdevOffset) {
        return keycode - kEvdevOffset;
    }
    if (keycode >= 86 + kEvdevOffset && keycode <= 88 + kEvdevOffset) {
        return keycode - kEvdevOffset;
    }
    for (size_t i = 0; i < sizeof(kExtendedKeys) / sizeof(kExtendedKeys[0]); i++) {
        if (kExtendedKeys[i].keycode == keycode) {
            return kExtendedKeys[i].scancode;
        }
    }
    return 0;
}
