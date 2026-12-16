/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ActionSearchRules.h"

NSIndexSet *ActionSearchSeparatorRows(NSArray *groups, NSArray *topMenus)
{
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 1; i < [groups count] && i < [topMenus count]; i++) {
        NSString *group = [groups objectAtIndex:i];
        BOOL otherGroup = ![group isEqualToString:[groups objectAtIndex:i - 1]];
        BOOL otherMenu = [group isEqualToString:@"menu"]
            && ![[topMenus objectAtIndex:i] isEqualToString:[topMenus objectAtIndex:i - 1]];
        if (otherGroup || otherMenu) {
            [rows addIndex:i];
        }
    }
    return rows;
}
