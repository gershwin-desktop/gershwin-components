/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The keysyms the VNC viewer sends for the characters of a key event, as
   the X backend reports them, checked against the names in X11/keysym.h. */

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSText.h>
#import "Testing.h"
#import "VNCKeys.h"

#include <X11/keysym.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("editing keys")
  PASS(VNCKeysymForCharacter(NSCarriageReturnCharacter, NO) == XK_Return, "Return");
  PASS(VNCKeysymForCharacter(NSEnterCharacter, NO) == XK_KP_Enter, "Enter on the keypad");
  PASS(VNCKeysymForCharacter(NSTabCharacter, NO) == XK_Tab, "Tab");
  PASS(VNCKeysymForCharacter(NSBackTabCharacter, YES) == XK_ISO_Left_Tab, "Shift-Tab");
  PASS(VNCKeysymForCharacter(0x1B, NO) == XK_Escape, "Escape");
  PASS(VNCKeysymForCharacter(NSDeleteCharacter, NO) == XK_BackSpace,
       "Backspace, which the X backend reports as DEL");
  PASS(VNCKeysymForCharacter(NSDeleteFunctionKey, NO) == XK_Delete, "the Delete key deletes forward");
  PASS(VNCKeysymForCharacter(NSInsertFunctionKey, NO) == XK_Insert, "Insert");
  END_SET("editing keys")

  START_SET("moving around")
  PASS(VNCKeysymForCharacter(NSUpArrowFunctionKey, NO) == XK_Up, "Up");
  PASS(VNCKeysymForCharacter(NSDownArrowFunctionKey, NO) == XK_Down, "Down");
  PASS(VNCKeysymForCharacter(NSLeftArrowFunctionKey, NO) == XK_Left, "Left");
  PASS(VNCKeysymForCharacter(NSRightArrowFunctionKey, NO) == XK_Right, "Right");
  PASS(VNCKeysymForCharacter(NSHomeFunctionKey, NO) == XK_Home, "Home");
  PASS(VNCKeysymForCharacter(NSEndFunctionKey, NO) == XK_End, "End");
  PASS(VNCKeysymForCharacter(NSPageUpFunctionKey, NO) == XK_Page_Up, "Page Up");
  PASS(VNCKeysymForCharacter(NSPageDownFunctionKey, NO) == XK_Page_Down, "Page Down");
  END_SET("moving around")

  START_SET("function keys")
  PASS(VNCKeysymForCharacter(NSF1FunctionKey, NO) == XK_F1, "F1");
  PASS(VNCKeysymForCharacter(NSF12FunctionKey, NO) == XK_F12, "F12");
  PASS(VNCKeysymForCharacter(NSF35FunctionKey, NO) == XK_F35, "F35, the last one");
  PASS(VNCKeysymForCharacter(NSPrintScreenFunctionKey, NO) == XK_Print, "Print Screen");
  PASS(VNCKeysymForCharacter(NSScrollLockFunctionKey, NO) == XK_Scroll_Lock, "Scroll Lock");
  PASS(VNCKeysymForCharacter(NSPauseFunctionKey, NO) == XK_Pause, "Pause");
  PASS(VNCKeysymForCharacter(NSMenuFunctionKey, NO) == XK_Menu, "Menu");
  PASS(VNCKeysymForCharacter(NSHelpFunctionKey, NO) == XK_Help, "Help");
  PASS(VNCKeysymForCharacter(NSUserFunctionKey, NO) == 0, "a function key without keysym is not sent");
  END_SET("function keys")

  START_SET("characters")
  PASS(VNCKeysymForCharacter('x', NO) == XK_x, "x is x, not Escape");
  PASS(VNCKeysymForCharacter('\'', NO) == XK_apostrophe, "an apostrophe is an apostrophe, not Tab");
  PASS(VNCKeysymForCharacter('\\', NO) == XK_backslash, "a backslash is a backslash, not Backspace");
  PASS(VNCKeysymForCharacter(' ', NO) == XK_space, "the space bar");
  PASS(VNCKeysymForCharacter('a', YES) == XK_A, "with Shift a letter is a capital");
  PASS(VNCKeysymForCharacter('1', YES) == XK_1, "Shift leaves other keys to the server's layout");
  PASS(VNCKeysymForCharacter(0x00E4, NO) == XK_adiaeresis, "a Latin-1 letter is its own keysym");
  PASS(VNCKeysymForCharacter(0x20AC, NO) == 0x010020AC, "the euro sign goes as a Unicode keysym");
  PASS(VNCKeysymForCharacter(0x05D0, NO) == 0x010005D0, "so does a Hebrew letter");
  PASS(VNCKeysymForCharacter(0xD83D, NO) == 0, "half of a surrogate pair is not sent");
  PASS(VNCKeysymForCharacter(0x01, NO) == 0, "a stray control character is not sent");
  END_SET("characters")

  [pool release];
  return 0;
}
