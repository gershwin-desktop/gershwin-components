/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "KeyboardSettings.h"

NSString *KeyboardShellEscaped(NSString *value)
{
    NSString *v = (value ? value : @"");
    return [v stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"];
}

NSDictionary *KeyboardDefaultsFromFileText(NSString *contents)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSArray *lines = [contents componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSString *line in lines) {
        NSRange eq = [line rangeOfString:@"="];
        if (eq.location == NSNotFound) {
            continue;
        }
        NSString *key = [[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *val = [[line substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        val = [val stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]];
        if ([key length] && [val length]) {
            [result setObject:val forKey:key];
        }
    }
    return result;
}

NSString *KeyboardDefaultFileText(NSString *model, NSString *layout,
                                  NSString *variant, NSString *options)
{
    NSMutableString *payload = [NSMutableString string];
    [payload appendFormat:@"XKBMODEL=\"%@\"\n", (model ? model : @"")];
    [payload appendFormat:@"XKBLAYOUT=\"%@\"\n", (layout ? layout : @"")];
    [payload appendFormat:@"XKBVARIANT=\"%@\"\n", (variant ? variant : @"")];
    [payload appendFormat:@"XKBOPTIONS=\"%@\"\n", (options ? options : @"")];
    return payload;
}

NSString *KeyboardAutostartScript(NSString *model, NSString *layout,
                                  NSString *variant, NSString *options,
                                  BOOL swapISOKeys)
{
    NSString *escapedLayout = KeyboardShellEscaped(layout);
    NSString *escapedVariant = KeyboardShellEscaped(variant);
    NSString *escapedOptions = KeyboardShellEscaped(options);
    NSString *escapedModel = KeyboardShellEscaped(model);

    NSMutableString *script = [NSMutableString string];
    [script appendString:@"#!/bin/sh\nset -e\n\nsetxkbmap_bin=\"/usr/local/bin/setxkbmap\"\n[ -x \"$setxkbmap_bin\" ] || setxkbmap_bin=\"/usr/bin/setxkbmap\"\n[ -x \"$setxkbmap_bin\" ] || exit 0\n\n$setxkbmap_bin -option '' >/dev/null 2>&1 || true\ncmd=\"$setxkbmap_bin -model '"];
    [script appendString:escapedModel];
    [script appendString:@"' -layout '"];
    [script appendString:escapedLayout];
    [script appendString:@"'\"\nif [ -n \""];
    [script appendString:escapedVariant];
    [script appendString:@"\" ]; then\n  cmd=\"$cmd -variant '"];
    [script appendString:escapedVariant];
    [script appendString:@"'\"\nfi\nif [ -n \""];
    [script appendString:escapedOptions];
    [script appendString:@"\" ]; then\n  cmd=\"$cmd -option '"];
    [script appendString:escapedOptions];
    [script appendString:@"'\"\nelse\n  cmd=\"$cmd -option ''\"\nfi\nsh -c \"$cmd\" >/dev/null 2>&1\n"];

    /* ISO keyboards with Command keys have the key left of 1 and the key
     * left of Z swapped against PC ISO boards, and the XKB model for them
     * identifies the board without remapping the two keycodes (49 and 94),
     * so the symbols are swapped back to match the printed keys. */
    if (swapISOKeys) {
        [script appendString:@"\n# Swap TLDE/LSGT for an ISO keyboard with Command keys\n"];
        [script appendString:@"if command -v xmodmap >/dev/null 2>&1; then\n"];
        [script appendString:@"  xmodmap -e 'keycode 49 = less greater less greater bar dagger bar' >/dev/null 2>&1 || true\n"];
        [script appendString:@"  xmodmap -e 'keycode 94 = asciicircum degree asciicircum degree notsign notsign notsign' >/dev/null 2>&1 || true\n"];
        [script appendString:@"fi\n"];
    }
    return script;
}
