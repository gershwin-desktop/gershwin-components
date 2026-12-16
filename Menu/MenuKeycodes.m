/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuKeycodes.h"

#import <X11/XKBlib.h>

NSArray<NSNumber *> *MenuKeycodesForKeysym(Display *display, KeySym keysym)
{
    NSMutableArray<NSNumber *> *codes = [NSMutableArray array];
    if (display == NULL || keysym == NoSymbol) {
        return codes;
    }

    int minCode = 0;
    int maxCode = 0;
    XDisplayKeycodes(display, &minCode, &maxCode);
    for (int code = minCode; code <= maxCode; code++) {
        if (XkbKeycodeToKeysym(display, (KeyCode)code, 0, 0) == keysym) {
            [codes addObject:@(code)];
        }
    }

    KeyCode named = XKeysymToKeycode(display, keysym);
    if (named != 0 && ![codes containsObject:@((int)named)]) {
        [codes addObject:@((int)named)];
        [codes sortUsingSelector:@selector(compare:)];
    }
    return codes;
}
