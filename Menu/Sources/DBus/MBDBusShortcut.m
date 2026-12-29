/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDBusShortcut.h"
#import <AppKit/NSEvent.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <ctype.h>
#include <locale.h>

/* GTK's catalogs are gettext catalogs. A system without libintl, such as
   NextBSD, has no GTK catalogs to read, so key names pass through as they
   are. */
#if __has_include(<libintl.h>)
#include <libintl.h>
#define MB_HAVE_LIBINTL 1
#endif

#ifdef MB_HAVE_LIBINTL
/* The English names GTK renders accelerator labels from; each is
   translated in GTK's catalogs with the "keyboard label" context. */
static const char *const MBGTKKeyLabels[] = {
    "Ctrl", "Shift", "Alt", "Super", "Meta", "Hyper", "Space", "Backslash", "Backspace",
    "Delete", "Return", "Enter", "Esc", "Home", "End", "Page_Up", "Page_Down", "Insert",
    "Tab", "Up", "Down", "Left", "Right", "KP_Space", "KP_Tab", "KP_Enter", "KP_Home",
    "KP_Left", "KP_Up", "KP_Right", "KP_Down", "KP_Page_Up", "KP_Page_Down", "KP_End",
    "KP_Begin", "KP_Insert", "KP_Delete"
};
#endif

NSString *MBDBusUntranslatedKeyName(NSString *name)
{
#ifndef MB_HAVE_LIBINTL
    return name;
#else
    static NSDictionary *names;
    static NSString *locale;
    /* GNUstep leaves the C locale at "C", where GTK's catalog would answer
       in English while the program speaks the user's language. */
    const char *current = setlocale(LC_MESSAGES, NULL);
    if (current == NULL || strcmp(current, "C") == 0 || strcmp(current, "POSIX") == 0) {
        current = setlocale(LC_MESSAGES, "");
    }
    NSString *now = [NSString stringWithUTF8String:current ? current : ""];
    if (names == nil || ![locale isEqualToString:now]) {
        NSMutableDictionary *map = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < sizeof(MBGTKKeyLabels) / sizeof(MBGTKKeyLabels[0]); i++) {
            char msgid[64];
            /* gettext spells a message context as "context\004msgid". */
            snprintf(msgid, sizeof(msgid), "keyboard label%c%s", 4, MBGTKKeyLabels[i]);
            for (const char *const *domain = (const char *const[]){ "gtk40", "gtk30", "gtk20", NULL };
                 *domain != NULL; domain++) {
                const char *translated = dgettext(*domain, msgid);
                if (translated != NULL && strcmp(translated, msgid) != 0) {
                    NSString *key = [[NSString stringWithUTF8String:translated] lowercaseString];
                    if ([key length] > 0 && map[key] == nil) {
                        map[key] = [NSString stringWithUTF8String:MBGTKKeyLabels[i]];
                    }
                    break;
                }
            }
        }
        names = [map copy];
        locale = now;
    }
    return names[[name lowercaseString]] ?: name;
#endif
}

/* The modifier a name stands for (with or without _L/_R), 0 for none. */
static NSUInteger MBModifierNamed(NSString *name)
{
    NSString *base = [MBDBusUntranslatedKeyName(name) lowercaseString];
    if ([base hasSuffix:@"_l"] || [base hasSuffix:@"_r"]) {
        base = [base substringToIndex:[base length] - 2];
    }
    static NSDictionary *table;
    if (table == nil) {
        table = @{
            @"ctrl": @(NSControlKeyMask), @"control": @(NSControlKeyMask),
            @"primary": @(NSControlKeyMask), @"shift": @(NSShiftKeyMask),
            @"alt": @(NSAlternateKeyMask), @"option": @(NSAlternateKeyMask),
            @"meta": @(NSCommandKeyMask), @"super": @(NSCommandKeyMask),
            @"hyper": @(NSCommandKeyMask), @"cmd": @(NSCommandKeyMask),
            @"command": @(NSCommandKeyMask)
        };
    }
    return [table[base] unsignedIntegerValue];
}

/* The key equivalent of a keysym in the Latin-1 range, where keysyms are
   the characters' code points. */
static NSString *MBCharacterOfKeysym(unsigned long keysym)
{
    if ((keysym >= 0x20 && keysym <= 0x7e) || (keysym >= 0xa0 && keysym <= 0xff)) {
        unichar c = (unichar)keysym;
        return [[NSString stringWithCharacters:&c length:1] lowercaseString];
    }
    return nil;
}

NSString *MBDBusKeyEquivalent(NSString *name)
{
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) {
        return nil;
    }
    name = MBDBusUntranslatedKeyName(name);
    if ([name length] == 1) {
        return [name lowercaseString];
    }
    NSString *lower = [name lowercaseString];
    static NSDictionary *table;
    if (table == nil) {
        table = @{
            @"return": @"\r", @"enter": @"\r", @"kp_enter": @"\r", @"kpad_enter": @"\r",
            @"tab": @"\t", @"kp_tab": @"\t", @"kpad_tab": @"\t", @"space": @" ",
            @"kp_space": @" ", @"kpad_space": @" ", @"escape": @"\033", @"esc": @"\033",
            @"backspace": @"\b", @"back_space": @"\b", @"back": @"\b",
            @"up": @"Up", @"kp_up": @"Up", @"down": @"Down", @"kp_down": @"Down",
            @"left": @"Left", @"kp_left": @"Left", @"right": @"Right", @"kp_right": @"Right",
            @"home": @"Home", @"kp_home": @"Home", @"end": @"End", @"kp_end": @"End",
            @"page_up": @"Page_Up", @"prior": @"Page_Up", @"kp_page_up": @"Page_Up",
            @"page_down": @"Page_Down", @"next": @"Page_Down", @"kp_page_down": @"Page_Down",
            @"insert": @"Insert", @"kp_insert": @"Insert", @"delete": @"Delete",
            @"delete_key": @"Delete", @"kp_delete": @"Delete", @"menu": @"Menu",
            @"print": @"Print", @"pause": @"Pause",
            /* GTK and X spell punctuation out; the menu shows the key. */
            @"minus": @"-", @"equal": @"=", @"bracketleft": @"[", @"bracketright": @"]",
            @"semicolon": @";", @"apostrophe": @"'", @"comma": @",", @"period": @".",
            @"slash": @"/", @"backslash": @"\\", @"grave": @"`", @"asciitilde": @"~",
            @"exclam": @"!", @"at": @"@", @"numbersign": @"#", @"dollar": @"$",
            @"percent": @"%", @"asciicircum": @"^", @"ampersand": @"&", @"asterisk": @"*",
            @"parenleft": @"(", @"parenright": @")", @"underscore": @"_", @"plus": @"+",
            @"braceleft": @"{", @"braceright": @"}", @"colon": @":", @"quotedbl": @"\"",
            @"less": @"<", @"greater": @">", @"question": @"?", @"bar": @"|",
            @"kp_add": @"+", @"kpad_add": @"+", @"kp_subtract": @"-", @"kpad_subtract": @"-",
            @"kp_multiply": @"*", @"kpad_multiply": @"*", @"kp_divide": @"/",
            @"kpad_divide": @"/"
        };
    }
    if (table[lower] != nil) {
        return table[lower];
    }
    if ([lower hasPrefix:@"kpad_"] && [lower length] == 6
        && isdigit([lower characterAtIndex:5])) {
        return [lower substringFromIndex:5];
    }
    if ([lower hasPrefix:@"f"] && [lower length] <= 3) {
        NSString *digits = [lower substringFromIndex:1];
        int number = [digits intValue];
        if (number >= 1 && number <= 35 && [[@(number) stringValue] isEqualToString:digits]) {
            return [NSString stringWithFormat:@"F%d", number];
        }
    }
    /* Other keysym names stay names (the grab looks them up again); a name
       X does not know is no key, rather than a guess at its first letter. */
    KeySym sym = XStringToKeysym([name UTF8String]);
    if (sym == NoSymbol) {
        sym = XStringToKeysym([lower UTF8String]);
    }
    if (sym == NoSymbol) {
        return nil;
    }
    NSString *character = MBCharacterOfKeysym(sym);
    if (character != nil) {
        return character;
    }
    const char *canonical = XKeysymToString(sym);
    return canonical != NULL ? [NSString stringWithUTF8String:canonical] : nil;
}

static BOOL MBFinish(NSString *found, NSUInteger mods, NSString **key, NSUInteger *modifiers)
{
    if ([found length] == 0) {
        return NO;
    }
    if (key != NULL) {
        *key = found;
    }
    if (modifiers != NULL) {
        *modifiers = mods;
    }
    return YES;
}

BOOL MBDBusShortcutFromProperty(id shortcut, NSString **key, NSUInteger *modifiers)
{
    if (![shortcut isKindOfClass:[NSArray class]] || [shortcut count] == 0) {
        return NO;
    }
    /* aas: the first of the combinations is the one menus show. */
    if ([shortcut[0] isKindOfClass:[NSArray class]]) {
        shortcut = shortcut[0];
    }
    NSUInteger mods = 0;
    NSString *found = nil;
    for (id part in shortcut) {
        NSString *name = nil;
        if ([part isKindOfClass:[NSNumber class]]) {
            unsigned long keysym = [part unsignedLongValue];
            NSString *character = MBCharacterOfKeysym(keysym);
            if (character != nil) {
                found = character;
                continue;
            }
            const char *text = XKeysymToString((KeySym)keysym);
            name = text != NULL ? [NSString stringWithUTF8String:text] : nil;
        } else if ([part isKindOfClass:[NSString class]]) {
            name = part;
        }
        NSUInteger modifier = name != nil ? MBModifierNamed(name) : 0;
        if (modifier != 0) {
            mods |= modifier;
        } else if (name != nil) {
            found = MBDBusKeyEquivalent(name) ?: found;
        }
    }
    return MBFinish(found, mods, key, modifiers);
}

BOOL MBDBusShortcutFromString(NSString *text, NSString **key, NSUInteger *modifiers)
{
    if (![text isKindOfClass:[NSString class]] || [text length] == 0) {
        return NO;
    }
    NSUInteger mods = 0;
    NSString *found = nil;
    NSRange open = [text rangeOfString:@"<"];
    if (open.location != NSNotFound && [text rangeOfString:@">"].location != NSNotFound
        && [text rangeOfString:@"+"].location == NSNotFound) {
        /* GTK's form: "<Primary><Shift>n". */
        NSScanner *scanner = [NSScanner scannerWithString:text];
        NSString *name = nil;
        while ([scanner scanString:@"<" intoString:NULL]) {
            if ([scanner scanUpToString:@">" intoString:&name]) {
                mods |= MBModifierNamed(name);
            }
            [scanner scanString:@">" intoString:NULL];
        }
        found = MBDBusKeyEquivalent([text substringFromIndex:[scanner scanLocation]]);
        return MBFinish(found, mods, key, modifiers);
    }
    /* "Ctrl++" is Control and the plus key: the last "+" is the key. */
    NSMutableArray *parts = [[text componentsSeparatedByString:@"+"] mutableCopy];
    if ([text hasSuffix:@"+"]) {
        while ([parts count] > 0 && [[parts lastObject] length] == 0) {
            [parts removeLastObject];
        }
        [parts addObject:@"+"];
    }
    for (NSString *part in parts) {
        NSString *name = [part stringByTrimmingCharactersInSet:
                                   [NSCharacterSet whitespaceCharacterSet]];
        if ([name length] == 0 && [part length] > 0) {
            name = @" ";
        }
        NSUInteger modifier = MBModifierNamed(name);
        if (modifier != 0) {
            mods |= modifier;
        } else if ([name length] > 0) {
            found = MBDBusKeyEquivalent(name) ?: found;
        }
    }
    return MBFinish(found, mods, key, modifiers);
}
