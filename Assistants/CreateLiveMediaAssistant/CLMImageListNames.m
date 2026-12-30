/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CLMImageListNames.h"

/* Where the parts of a name end.  A dot between digits belongs to a version
 * number, which must stay whole. */
static NSIndexSet *CLMSeparators(NSString *name)
{
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    NSMutableIndexSet *separators = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < [name length]; i++) {
        unichar c = [name characterAtIndex:i];
        BOOL inNumber = c == '.' && i > 0 && i + 1 < [name length]
            && [digits characterIsMember:[name characterAtIndex:i - 1]]
            && [digits characterIsMember:[name characterAtIndex:i + 1]];
        if ((c == '-' || c == '.') && !inNumber) {
            [separators addIndex:i];
        }
    }
    return separators;
}

NSArray *CLMImageListNames(NSArray *names)
{
    if ([[NSSet setWithArray:names] count] < 2) {
        return names;
    }

    NSString *first = names[0];
    NSUInteger head = 0;
    NSIndexSet *ends = CLMSeparators(first);
    for (NSUInteger i = [ends firstIndex]; i != NSNotFound;
         i = [ends indexGreaterThanIndex:i]) {
        NSString *part = [first substringToIndex:i + 1];
        BOOL shared = YES;
        for (NSString *name in names) {
            // Something must be left of every name
            shared = shared && [name hasPrefix:part] && [name length] > i + 1
                && [CLMSeparators(name) containsIndex:i];
        }
        if (!shared) {
            break;
        }
        head = i + 1;
    }

    NSUInteger tail = 0;
    for (NSUInteger i = [ends lastIndex]; i != NSNotFound;
         i = [ends indexLessThanIndex:i]) {
        NSUInteger length = [first length] - i;
        NSString *part = [first substringFromIndex:i];
        BOOL shared = YES;
        for (NSString *name in names) {
            shared = shared && [name hasSuffix:part] && [name length] > head + length
                && [CLMSeparators(name) containsIndex:[name length] - length];
        }
        if (!shared) {
            break;
        }
        tail = length;
    }

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *name in names) {
        [result addObject:[name substringWithRange:
            NSMakeRange(head, [name length] - head - tail)]];
    }
    return result;
}
