/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The scancodes the RDP viewer sends for X keycodes.  The server applies
   its own keyboard layout to them, so the keys must be the physical ones:
   the keycode NSEvent gives, sent as it was, was 8 keys off, and AltGr and
   the arrows arrived as other keys. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "RDPKeys.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("the main block")
  PASS(RDPScancodeForKeycode(9) == 0x01, "Escape");
  PASS(RDPScancodeForKeycode(10) == 0x02, "the 1 key");
  PASS(RDPScancodeForKeycode(24) == 0x10, "Q, the key AltGr makes @ of on a German layout");
  PASS(RDPScancodeForKeycode(38) == 0x1E, "A");
  PASS(RDPScancodeForKeycode(36) == 0x1C, "Return");
  PASS(RDPScancodeForKeycode(50) == 0x2A, "left Shift");
  PASS(RDPScancodeForKeycode(62) == 0x36, "right Shift");
  PASS(RDPScancodeForKeycode(37) == 0x1D, "left Control");
  PASS(RDPScancodeForKeycode(64) == 0x38, "left Alt");
  PASS(RDPScancodeForKeycode(66) == 0x3A, "Caps Lock");
  PASS(RDPScancodeForKeycode(91) == 0x53, "the keypad's period");
  PASS(RDPScancodeForKeycode(94) == 0x56, "the key between left Shift and Y on ISO keyboards");
  PASS(RDPScancodeForKeycode(96) == 0x58, "F12");
  PASS(!RDPScancodeIsExtended(RDPScancodeForKeycode(38)), "keys of the main block are not extended");
  END_SET("the main block")

  START_SET("the extended block")
  PASS(RDPScancodeForKeycode(108) == (RDPKeyExtended | 0x38), "AltGr is the extended Alt");
  PASS(RDPScancodeForKeycode(105) == (RDPKeyExtended | 0x1D), "right Control is the extended Control");
  PASS(RDPScancodeForKeycode(104) == (RDPKeyExtended | 0x1C),
       "the keypad's Enter is not Return");
  PASS(RDPScancodeForKeycode(111) == (RDPKeyExtended | 0x48), "Up, not keypad 8");
  PASS(RDPScancodeForKeycode(113) == (RDPKeyExtended | 0x4B), "Left, not keypad 4");
  PASS(RDPScancodeForKeycode(119) == (RDPKeyExtended | 0x53), "Delete, not the keypad's period");
  PASS(RDPScancodeForKeycode(133) == (RDPKeyExtended | 0x5B), "the left Windows key");
  PASS(RDPScancodeCode(RDPScancodeForKeycode(108)) == 0x38
       && RDPScancodeIsExtended(RDPScancodeForKeycode(108)),
       "the code and the extended flag are taken apart for sending");
  END_SET("the extended block")

  START_SET("keys no PC key stands for")
  PASS(RDPScancodeForKeycode(0) == 0, "no keycode");
  PASS(RDPScancodeForKeycode(8) == 0, "below the first key");
  PASS(RDPScancodeForKeycode(92) == 0, "the keycode xkb gives the level 3 shift, no key of its own");
  PASS(RDPScancodeForKeycode(255) == 0, "past the last key");
  END_SET("keys no PC key stands for")

  [pool release];
  return 0;
}
