/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The shortcuts DBusMenu programs publish (MBDBusShortcut): the shortcut
   property in its shapes, numeric keysyms, accelerator strings in the
   forms GTK, Qt and Electron write, translated GTK labels, named and
   function keys, punctuation, and names of no key. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBusShortcut.h"
#include <X11/keysym.h>

static NSString *Key;
static NSUInteger Mods;

static BOOL FromProperty(id shortcut)
{
    Key = nil;
    Mods = 0;
    return MBDBusShortcutFromProperty(shortcut, &Key, &Mods);
}

static BOOL FromString(NSString *text)
{
    Key = nil;
    Mods = 0;
    return MBDBusShortcutFromString(text, &Key, &Mods);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    const NSUInteger ctrl = NSControlKeyMask, shift = NSShiftKeyMask;
    const NSUInteger alt = NSAlternateKeyMask, cmd = NSCommandKeyMask;

    START_SET("the shortcut property")
        PASS(FromProperty(@[ @[ @"Control", @"n" ] ]) && [Key isEqual:@"n"] && Mods == ctrl,
             "aas: Control and a letter");
        PASS(FromProperty(@[ @"Control", @"Shift", @"N" ]) && [Key isEqual:@"n"]
             && Mods == (ctrl | shift), "a flat array; the letter in lower case");
        PASS(FromProperty(@[ @[ @"Control_L", @"Alt_R", @"Super", @"q" ] ])
             && Mods == (ctrl | alt | cmd), "left and right modifiers, Super as Command");
        PASS(FromProperty(@[ @[ @"Control", @"q" ], @[ @"Control", @"w" ] ])
             && [Key isEqual:@"q"], "of several combinations the first is shown");
        PASS(FromProperty(@[ @[ @"Control", @"plus" ] ]) && [Key isEqual:@"+"] && Mods == ctrl,
             "Control and plus keeps its key (QUIRKS S12)");
        PASS(FromProperty(@[ @[ @"Control", @"Page_Down" ] ]) && [Key isEqual:@"Page_Down"],
             "a named key");
        PASS(!FromProperty(@[ @[ @"Control" ] ]), "modifiers alone are no shortcut");
        PASS(!FromProperty(@[]) && !FromProperty(@"Control+N") && !FromProperty(nil),
             "an empty or wrongly typed property is none");
        PASS(!FromProperty(@[ @[ @"Control", @"NoSuchKeyName" ] ]),
             "a name of no key is none, not its first letter");
    END_SET("the shortcut property")

    START_SET("numeric keysyms")
        PASS(FromProperty(@[ @[ @(XK_Control_L), @(XK_s) ] ]) && [Key isEqual:@"s"]
             && Mods == ctrl, "Control_L and s as numbers");
        PASS(FromProperty(@[ @[ @(XK_Shift_R), @(XK_Super_L), @(XK_A) ] ]) && [Key isEqual:@"a"]
             && Mods == (shift | cmd), "an upper case keysym is the key in lower case");
        PASS(FromProperty(@[ @[ @(XK_Control_L), @(XK_eacute) ] ]) && [Key isEqual:@"é"],
             "a Latin-1 keysym is its character, not masked to ASCII (QUIRKS S11)");
        PASS(FromProperty(@[ @[ @(XK_Alt_L), @(XK_F4) ] ]) && [Key isEqual:@"F4"] && Mods == alt,
             "a function key by its keysym");
        PASS(FromProperty(@[ @[ @(XK_Control_L), @(XK_Return) ] ]) && [Key isEqual:@"\r"],
             "Return by its keysym");
    END_SET("numeric keysyms")

    START_SET("accelerator strings")
        PASS(FromString(@"Ctrl+Shift+N") && [Key isEqual:@"n"] && Mods == (ctrl | shift),
             "Qt's and Electron's form");
        PASS(FromString(@"<Primary><Shift>s") && [Key isEqual:@"s"] && Mods == (ctrl | shift),
             "GTK's form, Primary as Control");
        PASS(FromString(@"<Control>F5") && [Key isEqual:@"F5"] && Mods == ctrl,
             "GTK's form with a function key");
        PASS(FromString(@"Ctrl++") && [Key isEqual:@"+"] && Mods == ctrl,
             "Control and the plus key");
        PASS(FromString(@"Alt + Left") && [Key isEqual:@"Left"] && Mods == alt,
             "spaces around the parts");
        PASS(FromString(@"Option+Command+Escape") && [Key isEqual:@"\033"]
             && Mods == (alt | cmd), "Option and Command, Escape as its character");
        PASS(FromString(@"Ctrl+minus") && [Key isEqual:@"-"], "punctuation spelled out");
        PASS(FromString(@"Shift+KP_Add") && [Key isEqual:@"+"] && Mods == shift, "a keypad key");
        PASS(FromString(@"Ctrl+Delete") && [Key isEqual:@"Delete"], "Delete keeps its name");
        PASS(FromString(@"Ctrl+Space") && [Key isEqual:@" "], "Space as its character");
        PASS(FromString(@"F11") && [Key isEqual:@"F11"] && Mods == 0, "a bare function key");
        PASS(!FromString(@"") && !FromString(@"Ctrl+Shift") && !FromString((NSString *)@3),
             "no key, or not a string, is none");
        PASS(!FromString(@"F36") && !FromString(@"F0"), "F1 to F35 only");
    END_SET("accelerator strings")

    START_SET("key names")
        PASS_EQUAL(MBDBusKeyEquivalent(@"Tab"), @"\t", "Tab");
        PASS_EQUAL(MBDBusKeyEquivalent(@"BackSpace"), @"\b", "BackSpace");
        PASS_EQUAL(MBDBusKeyEquivalent(@"KP_Enter"), @"\r", "the keypad's Enter");
        PASS_EQUAL(MBDBusKeyEquivalent(@"Prior"), @"Page_Up", "Prior is Page_Up");
        PASS_EQUAL(MBDBusKeyEquivalent(@"KP_Home"), @"Home", "the keypad's Home");
        PASS_EQUAL(MBDBusKeyEquivalent(@"bracketleft"), @"[", "bracketleft");
        PASS_EQUAL(MBDBusKeyEquivalent(@"KPAD_7"), @"7", "a keypad digit");
        PASS_EQUAL(MBDBusKeyEquivalent(@"XF86Back"), @"XF86Back", "another keysym keeps its name");
        PASS_EQUAL(MBDBusKeyEquivalent(@"Q"), @"q", "a letter in lower case");
        PASS(MBDBusKeyEquivalent(@"") == nil && MBDBusKeyEquivalent(nil) == nil, "nothing");
    END_SET("key names")

    START_SET("translated GTK labels")
        /* Whatever the system's catalogs hold: an English name is its own
           name, and a label GTK translated comes back as the English
           one. */
        PASS_EQUAL(MBDBusUntranslatedKeyName(@"Ctrl"), @"Ctrl", "an English name stays");
        setenv("LANGUAGE", "de", 1);
        setenv("LC_ALL", "de_DE.UTF-8", 1);
        NSString *german = MBDBusUntranslatedKeyName(@"Strg");
        if ([german isEqual:@"Strg"]) {
            /* No German GTK catalog or locale on this system. */
            PASS(YES, "no German GTK catalog here; nothing to translate back");
        } else {
            PASS_EQUAL(german, @"Ctrl", "Strg is Ctrl");
            PASS(FromString(@"Strg+Umschalt+Entf") && [Key isEqual:@"Delete"]
                 && Mods == (ctrl | shift), "a German accelerator label");
        }
    END_SET("translated GTK labels")

    [pool release];
    return 0;
}
