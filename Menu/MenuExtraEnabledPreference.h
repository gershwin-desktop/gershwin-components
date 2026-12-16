/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The defaults key of the menu extras shown in the bar. */
extern NSString *const MenuExtraEnabledKey;

/* Whether the list of shown extras was given on the command line
   (-GSMenuExtraEnabled '(...)'): it then applies to this run only, and
   neither it nor anything made from it is saved. */
BOOL MenuExtraEnabledFromArguments(NSUserDefaults *defaults);

/* The extras to show, or nil when no list was ever saved (all are shown).
   A saved list gets the extras that ask to be there from the start
   (defaultEnabled) added once, and is saved again with them; a list from
   the command line is used as it is and never saved. */
NSSet *MenuExtraEnabledSet(NSUserDefaults *defaults, NSArray<NSString *> *defaultEnabled);
