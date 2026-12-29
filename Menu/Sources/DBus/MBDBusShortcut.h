/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The shortcuts DBusMenu programs publish, turned into a key equivalent
 * and AppKit modifiers (Q233-Q237).  Pure: no connection to anything.
 *
 * Keys come out as the bar shows them and the grabs read them
 * (MBKeysymForKeyEquivalent): one character, lower case for letters
 * ("n", "+", "\r" for Return), or a keysym name for keys without one
 * ("F5", "Up", "Page_Up", "Delete"). */

/* The "shortcut" property (aas: [["Control", "Shift", "n"]]; also a flat
   array, and keysyms as numbers); NO when it names no key. */
BOOL MBDBusShortcutFromProperty(id shortcut, NSString **key, NSUInteger *modifiers);

/* An accelerator string: "Ctrl+Shift+N", GTK's "<Primary><Shift>n", and
   the labels GTK translates ("Strg+Umschalt+Entf", Q236); NO when it names
   no key. */
BOOL MBDBusShortcutFromString(NSString *text, NSString **key, NSUInteger *modifiers);

/* One key name (a keysym name, a GTK label, a character) as a key
   equivalent; nil for a name of no known key. */
NSString *MBDBusKeyEquivalent(NSString *name);

/* The English name of a key label GTK translated (keyboard label context
   of GTK's own message catalogs, in the languages of the environment, as
   the GTK program finds them); the name itself when it is none. */
NSString *MBDBusUntranslatedKeyName(NSString *name);

/* The labels GTK's catalogs below directories translate, for languages
   (best first): the translation in lower case to the English name. */
NSDictionary *MBGTKKeyLabelTranslations(NSArray *languages, NSArray *directories);
