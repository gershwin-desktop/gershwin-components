/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuTitle.h"
/* For the numbers of keys only; nothing of AppKit is linked. */
#import <AppKit/NSEvent.h>

NSString *BTMenuTitle(NSString *text)
{
    NSMutableString *title = [NSMutableString string];
    NSUInteger length = [text length];
    NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
    for (NSUInteger i = 0; i < length; i++) {
        unichar character = [text characterAtIndex:i];
        if (character == '(' && i + 3 < length && [text characterAtIndex:i + 1] == '&'
            && [text characterAtIndex:i + 2] != '&' && [text characterAtIndex:i + 3] == ')') {
            i += 3;
            continue;
        }
        if (character == '&') {
            if (i + 1 == length) {
                continue;
            }
            unichar next = [text characterAtIndex:i + 1];
            if (next == '&') {
                i++;
            } else if (![space characterIsMember:next]) {
                /* One before a space is meant as it is. */
                continue;
            }
        }
        [title appendFormat:@"%C", character];
    }
    return [title stringByTrimmingCharactersInSet:space];
}

/* Programs write the names in the language of their menus. */
static NSDictionary *modifiers(void)
{
    static NSDictionary *names = nil;
    if (names == nil) {
        NSNumber *control = @(NSControlKeyMask);
        NSNumber *shift = @(NSShiftKeyMask);
        NSNumber *alternate = @(NSAlternateKeyMask);
        names = [@{
            @"ctrl": control, @"control": control, @"strg": control,
            @"shift": shift, @"umschalt": shift, @"umsch": shift, @"maj": shift,
            @"may\u00fas": shift, @"mayus": shift, @"maiusc": shift,
            @"alt": alternate
        } retain];
    }
    return names;
}

static NSDictionary *namedKeys(void)
{
    static NSDictionary *names = nil;
    if (names == nil) {
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        NSDictionary *spellings = @{
            @(NSDeleteFunctionKey): @"del delete entf suppr supr canc",
            @(NSInsertFunctionKey): @"ins insert einfg inser",
            @(NSHomeFunctionKey): @"home pos1 origine inicio",
            @(NSEndFunctionKey): @"end ende fin",
            @(NSPageUpFunctionKey): @"pgup pageup prior bild-auf",
            @(NSPageDownFunctionKey): @"pgdn pgdown pagedown next bild-ab",
            @(NSUpArrowFunctionKey): @"up uparrow",
            @(NSDownArrowFunctionKey): @"down downarrow",
            @(NSLeftArrowFunctionKey): @"left leftarrow links",
            @(NSRightArrowFunctionKey): @"right rightarrow rechts",
            @(NSPauseFunctionKey): @"pause break",
            @('\r'): @"enter return eingabe",
            @('\t'): @"tab",
            @('\b'): @"backspace bksp back",
            @(' '): @"space leertaste",
            @(0x1b): @"esc escape"
        };
        for (NSNumber *key in spellings) {
            for (NSString *name in [[spellings objectForKey:key] componentsSeparatedByString:@" "]) {
                [all setObject:key forKey:name];
            }
        }
        for (int i = 1; i <= 24; i++) {
            [all setObject:@(NSF1FunctionKey + i - 1) forKey:[NSString stringWithFormat:@"f%d", i]];
        }
        names = [all copy];
    }
    return names;
}

NSDictionary *BTMenuShortcut(NSString *text)
{
    NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
    NSString *rest = [text stringByTrimmingCharactersInSet:space];
    NSString *key = nil;
    if ([rest isEqual:@"+"] || [rest hasSuffix:@"++"]) {
        /* The key is the character that separates the others. */
        key = @"+";
        rest = [rest length] > 1 ? [rest substringToIndex:[rest length] - 2] : nil;
    }
    NSMutableArray *names = [NSMutableArray arrayWithArray:[rest componentsSeparatedByString:@"+"] ?: @[]];
    if (key == nil) {
        key = [[[names lastObject] stringByTrimmingCharactersInSet:space] lowercaseString];
        [names removeLastObject];
    }
    NSUInteger mask = 0;
    for (NSString *name in names) {
        NSNumber *modifier = [modifiers() objectForKey:
            [[name stringByTrimmingCharactersInSet:space] lowercaseString]];
        if (modifier == nil) {
            return @{};
        }
        mask |= [modifier unsignedIntegerValue];
    }
    NSNumber *named = [namedKeys() objectForKey:
        [key stringByReplacingOccurrencesOfString:@" " withString:@""]];
    if (named != nil) {
        /* Shown as they are: with Command, many of these keys belong to the
           desktop, such as Command-Tab. */
        return @{ @"keyEquivalent": [NSString stringWithFormat:@"%C", [named unsignedShortValue]],
                  @"keyEquivalentModifierMask": @(mask) };
    }
    if ([key length] != 1) {
        return @{};
    }
    /* Command-Q quits every application here.  Programs that end with
       Control-Q end that way too, and in others it is something else. */
    BOOL isQuit = mask == NSControlKeyMask && [key isEqual:@"q"];
    if ((mask & NSControlKeyMask) && !isQuit) {
        /* What Control does in the program, Command does on this desktop. */
        mask = (mask & ~(NSUInteger)NSControlKeyMask) | NSCommandKeyMask;
        return @{ @"keyEquivalent": key, @"keyEquivalentModifierMask": @(mask), @"shortcutViaMenu": @YES };
    }
    return @{ @"keyEquivalent": key, @"keyEquivalentModifierMask": @(mask) };
}
