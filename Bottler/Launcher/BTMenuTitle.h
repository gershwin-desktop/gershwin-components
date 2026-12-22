/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * The title without the marks for the keyboard: "&Save" is Save, "A && B"
 * is A & B, and the letter some languages add in parentheses goes away.
 */
NSString *BTMenuTitle(NSString *text);

/**
 * keyEquivalent, keyEquivalentModifierMask and, when Menu has to act on the
 * keys because the program knows others, shortcutViaMenu, for the text at the
 * right edge of an item.  Empty for a text that names no single key.
 */
NSDictionary *BTMenuShortcut(NSString *text);
