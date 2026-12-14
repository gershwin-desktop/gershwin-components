/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuCloseKey.h"

BOOL MenuEventClosesWindow(NSEvent *event)
{
    NSUInteger modifiers = [event modifierFlags] & NSDeviceIndependentModifierFlagsMask;
    return (modifiers & (NSCommandKeyMask | NSShiftKeyMask | NSControlKeyMask)) == NSCommandKeyMask
        && [[event charactersIgnoringModifiers] isEqualToString:@"w"];
}
