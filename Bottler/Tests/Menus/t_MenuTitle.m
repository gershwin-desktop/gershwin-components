/* t_MenuTitle.m - titles and keys as Windows programs write them. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/NSEvent.h>
#import "Testing.h"
#import "BTMenuTitle.h"

static BOOL shortcut(NSString *text, unichar key, NSUInteger mask, BOOL viaMenu)
{
    NSDictionary *result = BTMenuShortcut(text);
    return [[result objectForKey:@"keyEquivalent"] isEqual:[NSString stringWithFormat:@"%C", key]]
        && [[result objectForKey:@"keyEquivalentModifierMask"] unsignedIntegerValue] == mask
        && [[result objectForKey:@"shortcutViaMenu"] boolValue] == viaMenu;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    PASS_EQUAL(BTMenuTitle(@"&Save As..."), @"Save As...", "the mark of the keyboard goes away");
    PASS_EQUAL(BTMenuTitle(@"Find && Re&place"), @"Find & Replace", "two of them are one ampersand");
    PASS_EQUAL(BTMenuTitle(@"Cut & Paste"), @"Cut & Paste", "one before a space stays");
    PASS_EQUAL(BTMenuTitle(@"\u958b\u304f(&O)..."), @"\u958b\u304f...", "a letter in parentheses goes away");
    PASS_EQUAL(BTMenuTitle(@"Size (big)"), @"Size (big)", "other parentheses stay");
    PASS_EQUAL(BTMenuTitle(@"Odd&"), @"Odd", "one at the end");
    PASS_EQUAL(BTMenuTitle(@""), @"", "no title at all");

    PASS(shortcut(@"Ctrl+S", 's', NSCommandKeyMask, YES), "Control is Command here, and Menu sends it");
    PASS(shortcut(@"Ctrl+Shift+S", 's', NSCommandKeyMask | NSShiftKeyMask, YES), "with Shift");
    PASS(shortcut(@"CTRL + Alt + P", 'p', NSCommandKeyMask | NSAlternateKeyMask, YES), "any case, with spaces");
    PASS(shortcut(@"Strg+Umschalt+N", 'n', NSCommandKeyMask | NSShiftKeyMask, YES), "German names");
    PASS(shortcut(@"Ctrl+Maj+Z", 'z', NSCommandKeyMask | NSShiftKeyMask, YES), "French names");
    PASS(shortcut(@"Ctrl++", '+', NSCommandKeyMask, YES), "the plus key");
    PASS(shortcut(@"Ctrl+-", '-', NSCommandKeyMask, YES), "the minus key");
    PASS(shortcut(@"F5", NSF5FunctionKey, 0, NO), "a function key alone");
    PASS(shortcut(@"Shift+F3", NSF3FunctionKey, NSShiftKeyMask, NO), "and with Shift");
    PASS(shortcut(@"Alt+F4", NSF4FunctionKey, NSAlternateKeyMask, NO), "and with Alt");
    PASS(shortcut(@"Ctrl+Q", 'q', NSControlKeyMask, NO), "Command-Q stays for Quit");
    PASS(shortcut(@"Ctrl+Shift+Q", 'q', NSCommandKeyMask | NSShiftKeyMask, YES), "with another key it is free");
    PASS(shortcut(@"Ctrl+Tab", '\t', NSControlKeyMask, NO), "Control-Tab must not become Command-Tab");
    PASS(shortcut(@"Ctrl+F4", NSF4FunctionKey, NSControlKeyMask, NO), "nor Control-F4 the end of the program");
    PASS(shortcut(@"Entf", NSDeleteFunctionKey, 0, NO), "a German key name");
    PASS(shortcut(@"Page Up", NSPageUpFunctionKey, 0, NO), "a name of two words");
    PASS([BTMenuShortcut(@"Ctrl+X, Ctrl+C") count] == 0, "two keys after another are not one");
    PASS([BTMenuShortcut(@"Middle Click") count] == 0, "something else than a key");
    PASS([BTMenuShortcut(@"") count] == 0 && [BTMenuShortcut(@"Ctrl+") count] == 0, "nothing, and half of one");
    PASS([BTMenuShortcut(@"+") count] > 0 && [BTMenuShortcut(@"+++++") count] == 0, "only plus signs");
    [pool release];
    return 0;
}
