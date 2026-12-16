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

NSArray *ActionSearchPathCompletions(NSString *query, NSArray *(^contents)(NSString *folder))
{
    NSMutableArray *matches = [NSMutableArray array];
    if ([query length] == 0) {
        return matches;
    }
    /* Expanding and standardizing drop a trailing slash, which says the
       folder itself is meant, so it is noted first. */
    BOOL inside = [query hasSuffix:@"/"];
    NSString *expanded = [query stringByExpandingTildeInPath];
    NSString *folder = [(inside ? expanded : [expanded stringByDeletingLastPathComponent])
                           stringByStandardizingPath];
    NSString *prefix = inside ? @"" : [[expanded lastPathComponent] lowercaseString];
    if ([folder length] == 0) {
        folder = @"/";
    }
    for (NSString *name in contents(folder)) {
        /* hasPrefix: answers NO for an empty prefix. */
        if ([prefix length] == 0 || [[name lowercaseString] hasPrefix:prefix]) {
            [matches addObject:[folder stringByAppendingPathComponent:name]];
        }
    }
    return matches;
}
