/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The search box under the menu bar takes the keyboard without becoming the
   active window, so when it closes Menu has to hand the keyboard back to the
   window that was frontmost - but only when the user did not give it to
   another program meanwhile.  MenuFocusReturnTarget decides that; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuFocusReturn.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuFocusReturn");

    const unsigned long editor = 0x1400014;

    PASS(MenuFocusReturnTarget(editor, YES, MenuKeyboardHolderMenu) == editor,
         "the keyboard goes back to the frontmost window while Menu still has it");
    PASS(MenuFocusReturnTarget(editor, YES, MenuKeyboardHolderNobody) == editor,
         "the keyboard goes back when X left it with the root window");
    PASS(MenuFocusReturnTarget(editor, YES, MenuKeyboardHolderOther) == 0,
         "a program the user switched to keeps the keyboard");
    PASS(MenuFocusReturnTarget(editor, NO, MenuKeyboardHolderNobody) == 0,
         "a window that closed meanwhile is not activated");
    PASS(MenuFocusReturnTarget(0, YES, MenuKeyboardHolderMenu) == 0,
         "nothing is activated when no window was frontmost");

    END_SET("MenuFocusReturn");
    [pool release];
    return 0;
}
