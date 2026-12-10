/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Turns a stored key combination such as "cmd+shift+5" into the form menus
   show it in, "⇧⌘5": modifier symbols in the fixed order Control, Option,
   Shift, Command, followed by the key. Returns the input unchanged when it
   holds no recognizable key. */
NSString *GSDisplayStringForKeyCombo(NSString *keyCombo);
