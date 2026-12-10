/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSKeyComboFormatting.h"

/* Order in which modifier symbols are written, so the same combination
   always reads the same whatever order it was stored in. */
static NSString *const kModifierSymbols[] = {
    @"⌃", /* Control */
    @"⌥", /* Option (alt) */
    @"⇧", /* Shift */
    @"⌘", /* Command */
};

static NSInteger ModifierIndexForName(NSString *name)
{
    NSString *lower = [name lowercaseString];
    if ([lower isEqualToString:@"ctrl"] || [lower isEqualToString:@"control"]) {
        return 0;
    }
    if ([lower isEqualToString:@"alt"] || [lower isEqualToString:@"option"]
        || [lower isEqualToString:@"mod1"]) {
        return 1;
    }
    if ([lower isEqualToString:@"shift"]) {
        return 2;
    }
    if ([lower isEqualToString:@"cmd"] || [lower isEqualToString:@"command"]
        || [lower isEqualToString:@"super"] || [lower isEqualToString:@"mod4"]) {
        return 3;
    }
    return -1;
}

NSString *GSDisplayStringForKeyCombo(NSString *keyCombo)
{
    if ([keyCombo length] == 0) {
        return keyCombo;
    }

    /* Shortcuts are stored with "+" between the parts; some older ones use
       "-". A trailing separator means the key itself is that character. */
    NSString *separator = ([keyCombo rangeOfString:@"+"].location != NSNotFound) ? @"+" : @"-";
    NSMutableArray *parts = [[[keyCombo componentsSeparatedByString:separator] mutableCopy] autorelease];
    if ([parts count] > 1 && [[parts lastObject] length] == 0) {
        [parts removeLastObject];
        [parts replaceObjectAtIndex:[parts count] - 1 withObject:separator];
    }

    BOOL present[4] = { NO, NO, NO, NO };
    NSString *key = nil;
    for (NSString *part in parts) {
        NSInteger index = ModifierIndexForName(part);
        if (index >= 0) {
            present[index] = YES;
        } else if ([part length] > 0) {
            key = part;
        }
    }
    if (key == nil) {
        return keyCombo;
    }

    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = 0; i < 4; i++) {
        if (present[i]) {
            [result appendString:kModifierSymbols[i]];
        }
    }
    [result appendString:([key length] == 1) ? [key uppercaseString] : [key capitalizedString]];
    return result;
}
