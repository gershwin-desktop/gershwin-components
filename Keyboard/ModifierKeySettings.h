/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Which keys act as Control, Option and Command. The X11 back end of every
 * application reads two keys for each from NSGlobalDomain, as X keysym
 * names, when the application starts.  Kept apart from the views so the
 * tests need no display. */

/* The keys to choose from: dictionaries with the "title" (English, the key
 * of the localized title) and the "keysym".  The first is "None", whose
 * keysym is NoSymbol. */
NSArray *ModifierKeyChoices(void);

/* The keysym name in effect for a default such as GSFirstCommandKey whose
 * stored value is stored: nil means the back end's own choice for it. */
NSString *ModifierKeyInEffect(NSString *defaultName, NSString *stored);

/* The NSGlobalDomain contents domain with keysym set for defaultName and
 * everything else kept. */
NSDictionary *ModifierKeyDomain(NSDictionary *domain, NSString *defaultName, NSString *keysym);
