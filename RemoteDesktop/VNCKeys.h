/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The X keysym a VNC server expects for a character of a key event, as
 * NSEvent's charactersIgnoringModifiers gives it: the function key
 * characters (arrows, F1 to F35, Home, Page Up and the like) and the
 * control characters for Return, Tab, Escape and Backspace become their
 * keysyms, Latin-1 characters are their own keysyms, and any other
 * character is sent as the Unicode keysym 0x01000000 + code point.  With
 * shift, a to z become capitals, as the server expects for a held Shift.
 * 0 for a character no keysym stands for, which is then not sent. */
uint32_t VNCKeysymForCharacter(unichar character, BOOL shift);
