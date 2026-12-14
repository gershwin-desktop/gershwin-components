/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* RDP sends keys as the scancodes of a PC keyboard (scan code set 1), not
 * as characters, so the server applies its own keyboard layout.  NSEvent's
 * keyCode is the X keycode, which with the evdev keycodes every current X
 * server uses is the Linux key number plus 8.  The keys of the extended
 * block (arrows, Home, Insert, right Control, AltGr, the Windows keys, the
 * keypad's Enter and slash) carry the RDPKeyExtended bit and are sent with
 * the extended flag. */
enum {
    RDPKeyExtended = 0x100
};

/* The scancode for an X keycode, with RDPKeyExtended for the extended
 * block; 0 for a keycode no PC key stands for, which is then not sent. */
uint32_t RDPScancodeForKeycode(unsigned int keycode);

/* The scancode without the extended bit. */
static inline uint16_t RDPScancodeCode(uint32_t scancode)
{
    return (uint16_t)(scancode & 0xFF);
}

static inline BOOL RDPScancodeIsExtended(uint32_t scancode)
{
    return (scancode & RDPKeyExtended) != 0;
}
