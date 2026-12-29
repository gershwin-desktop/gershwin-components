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
#import "MBMessageCatalog.h"
#include <X11/keysym.h>
#include <unistd.h>

static NSString *Key;
static NSUInteger Mods;

static BOOL FromProperty(id shortcut)
{
    Key = nil;
    Mods = 0;
    return MBDBusShortcutFromProperty(shortcut, &Key, &Mods);
}

/* A GNU message catalog of entries (id to translation), in the byte
   order big says; a NUL in an id or translation stays, as in a plural
   entry. */
static NSData *Catalog(NSArray *entries, BOOL big)
{
    NSUInteger count = [entries count];
    NSMutableData *head = [NSMutableData data];
    NSMutableData *strings = [NSMutableData data];
    NSUInteger tables = 28, start = tables + count * 16;
    NSMutableData *originals = [NSMutableData data], *translations = [NSMutableData data];
    void (^word)(NSMutableData *, uint32_t) = ^(NSMutableData *data, uint32_t value) {
        uint32_t stored = big ? NSSwapHostIntToBig(value) : NSSwapHostIntToLittle(value);
        [data appendBytes:&stored length:4];
    };
    for (int side = 0; side < 2; side++) {
        for (NSArray *entry in entries) {
            NSData *text = [entry[side] dataUsingEncoding:NSUTF8StringEncoding];
            word(side == 0 ? originals : translations, (uint32_t)[text length]);
            word(side == 0 ? originals : translations, (uint32_t)(start + [strings length]));
            [strings appendData:text];
            [strings appendBytes:"" length:1];
        }
    }
    word(head, 0x950412de);
    word(head, 0);
    word(head, (uint32_t)count);
    word(head, (uint32_t)tables);
    word(head, (uint32_t)(tables + count * 8));
    word(head, 0);
    word(head, 0);
    [head appendData:originals];
    [head appendData:translations];
    [head appendData:strings];
    return head;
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

    NSArray *entries = @[ @[ @"keyboard label\004Ctrl", @"Strg" ],
                          @[ @"keyboard label\004Shift", @"Umschalt" ],
                          @[ @"Open", @"\u00d6ffnen" ],
                          @[ @"keyboard label\004Delete", @"Entf" ],
                          @[ @"%d file\000%d files", @"%d Datei\000%d Dateien" ] ];
    START_SET("message catalogs")
        for (int big = 0; big < 2; big++) {
            NSDictionary *read = MBMessageCatalogEntries(Catalog(entries, big), @"keyboard label\004");
            PASS_EQUAL(read, (@{ @"Ctrl": @"Strg", @"Shift": @"Umschalt", @"Delete": @"Entf" }),
                       "the entries of one context, written %s", big ? "big-endian" : "little-endian");
        }
        NSDictionary *all = MBMessageCatalogEntries(Catalog(entries, NO), nil);
        PASS_EQUAL(all[@"Open"], @"\u00d6ffnen", "an entry in UTF-8");
        PASS_EQUAL(all[@"%d file"], @"%d Datei", "a plural entry gives its singular");
        NSData *whole = Catalog(entries, NO);
        PASS(MBMessageCatalogEntries([whole subdataWithRange:NSMakeRange(0, [whole length] - 20)], nil) == nil,
             "a cut catalog is refused");
        PASS(MBMessageCatalogEntries([@"no catalog at all here" dataUsingEncoding:NSUTF8StringEncoding], nil) == nil,
             "a file that is no catalog is refused");
        PASS(MBMessageCatalogEntries([NSData data], nil) == nil, "and an empty one");
    END_SET("message catalogs")

    START_SET("the languages looked up")
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LANG": @"de_DE.UTF-8" }),
                   (@[ @"de_DE.UTF-8", @"de_DE", @"de" ]), "a locale and its shorter names");
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LANG": @"en_US.UTF-8", @"LC_MESSAGES": @"fr_FR" }),
                   (@[ @"fr_FR", @"fr" ]), "LC_MESSAGES before LANG");
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LC_ALL": @"sv_SE", @"LC_MESSAGES": @"fr_FR" }),
                   (@[ @"sv_SE", @"sv" ]), "LC_ALL before both");
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LANG": @"de_AT.UTF-8", @"LANGUAGE": @"nl:de" }),
                   (@[ @"nl", @"de", @"de_AT.UTF-8", @"de_AT" ]), "the LANGUAGE list first");
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LANG": @"C", @"LANGUAGE": @"de" }), @[],
                   "LANGUAGE does not count in the C locale");
        PASS_EQUAL(MBMessageCatalogLanguages(@{}), @[], "no locale, no language");
        PASS_EQUAL(MBMessageCatalogLanguages(@{ @"LANG": @"ca_ES.UTF-8@valencia" }),
                   (@[ @"ca_ES.UTF-8@valencia", @"ca_ES@valencia", @"ca@valencia", @"ca_ES", @"ca" ]),
                   "a modifier is kept as long as it can be");
    END_SET("the languages looked up")

    START_SET("translated GTK labels")
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_DBusShortcut-%d", (int)getpid()]];
        NSString *local = [root stringByAppendingPathComponent:@"local"];
        NSString *system = [root stringByAppendingPathComponent:@"system"];
        NSFileManager *files = [NSFileManager defaultManager];
        void (^install)(NSString *, NSString *, NSString *, NSArray *) =
            ^(NSString *directory, NSString *language, NSString *domain, NSArray *items) {
                NSString *path = MBMessageCatalogPath(directory, language, domain);
                [files createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                 withIntermediateDirectories:YES attributes:nil error:NULL];
                [Catalog(items, NO) writeToFile:path atomically:NO];
            };
        install(local, @"de", @"gtk30", entries);
        install(system, @"de", @"gtk40", @[ @[ @"keyboard label\004Ctrl", @"Strg" ] ]);
        install(system, @"fr", @"gtk30", @[ @[ @"keyboard label\004Ctrl", @"Ctrl" ],
                                            @[ @"keyboard label\004Delete", @"Suppr" ] ]);
        NSArray *directories = @[ system, local ];
        NSDictionary *german = MBGTKKeyLabelTranslations(@[ @"de_DE", @"de" ], directories);
        PASS_EQUAL(german[@"strg"], @"Ctrl", "Strg is Ctrl");
        PASS_EQUAL(german[@"umschalt"], @"Shift", "Umschalt is Shift, from another GTK's catalog");
        PASS_EQUAL(german[@"entf"], @"Delete", "and Entf is Delete");
        NSDictionary *french = MBGTKKeyLabelTranslations(@[ @"fr" ], directories);
        PASS(french[@"ctrl"] == nil, "a label left in English is not listed");
        PASS_EQUAL(french[@"suppr"], @"Delete", "Suppr is Delete");
        PASS_EQUAL(MBGTKKeyLabelTranslations(@[ @"it" ], directories), @{},
                   "a language without catalogs translates nothing");
        PASS_EQUAL(MBGTKKeyLabelTranslations(@[ @"nl", @"de" ], directories)[@"strg"], @"Ctrl",
                   "the next language is tried");
        [files removeItemAtPath:root error:NULL];

        /* The installed catalogs, for the language of the test. */
        PASS_EQUAL(MBDBusUntranslatedKeyName(@"Ctrl"), @"Ctrl", "an English name stays");
        setenv("LANGUAGE", "de", 1);
        setenv("LC_ALL", "de_DE.UTF-8", 1);
        NSString *installed = MBDBusUntranslatedKeyName(@"Strg");
        if ([installed isEqual:@"Strg"]) {
            PASS(YES, "no German GTK catalog installed here; nothing to translate back");
        } else {
            PASS_EQUAL(installed, @"Ctrl", "Strg is Ctrl with the installed catalogs");
            PASS(FromString(@"Strg+Umschalt+Entf") && [Key isEqual:@"Delete"]
                 && Mods == (ctrl | shift), "a German accelerator label");
        }
    END_SET("translated GTK labels")

    [pool release];
    return 0;
}
