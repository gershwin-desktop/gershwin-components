/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The text the Keyboard pane writes when a layout is applied: the per-user
 * login script and the system-wide /etc/default/keyboard.  Kept apart from
 * the pane's views so the tests can check both files without a display. */

/* value with every single quote written as '\'' so it can stand between
 * single quotes in a shell command; nil gives an empty string. */
NSString *KeyboardShellEscaped(NSString *value);

/* The KEY=value pairs of /etc/default/keyboard, without the quotes around
 * the values; empty keys and values are left out. */
NSDictionary *KeyboardDefaultsFromFileText(NSString *contents);

/* The /etc/default/keyboard text for a model, layout, variant and options;
 * nil strings are written as empty values. */
NSString *KeyboardDefaultFileText(NSString *model, NSString *layout,
                                  NSString *variant, NSString *options);

/* The shell script that puts the layout back at login: setxkbmap with the
 * model, layout and, when not empty, variant and options, and for an ISO
 * keyboard with Command keys the xmodmap swap of the two keys that sit the
 * other way round on those boards. */
NSString *KeyboardAutostartScript(NSString *model, NSString *layout,
                                  NSString *variant, NSString *options,
                                  BOOL swapISOKeys);
