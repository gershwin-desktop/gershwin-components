/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Whether the key event is Command-W, Close Window.  Menu has no File menu
 * whose Close Window item would give its own windows that key, so they ask
 * this in -performKeyEquivalent: and close themselves. */
BOOL MenuEventClosesWindow(NSEvent *event);
