/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CLMSourceAddress.h"

NSString *CLMSourceAddress(NSString *text)
{
    NSString *address = [text stringByTrimmingCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    /* NSURL takes nearly anything, so blanks inside (running text, several
     * lines) are turned down here. */
    if ([address rangeOfCharacterFromSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
        return nil;
    }
    NSURL *url = [NSURL URLWithString:address];
    NSString *scheme = [[url scheme] lowercaseString];
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) {
        return nil;
    }
    return [[url host] length] > 0 ? address : nil;
}
