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

NSArray *ActionSearchPathCommands(NSString *path, NSString *query, NSArray *excluded,
                                  NSUInteger limit,
                                  NSArray *(^contents)(NSString *folder),
                                  BOOL (^isCommand)(NSString *file))
{
    NSMutableArray *commands = [NSMutableArray array];
    NSMutableSet *names = [NSMutableSet setWithArray:excluded ?: @[]];
    for (NSString *folder in [path componentsSeparatedByString:@":"]) {
        if ([folder length] == 0) {
            continue;
        }
        for (NSString *name in contents(folder)) {
            if ([commands count] >= limit) {
                return commands;
            }
            if ([names containsObject:name] || ![[name lowercaseString] hasPrefix:query]) {
                continue;
            }
            NSString *file = [folder stringByAppendingPathComponent:name];
            if (isCommand(file)) {
                [commands addObject:file];
                [names addObject:name];
            }
        }
    }
    return commands;
}

CGFloat ActionSearchBoxWidthForList(CGFloat boxWidth, CGFloat listWidth,
                                    CGFloat listBorder, CGFloat pointWidth)
{
    if (listWidth - boxWidth > listBorder + pointWidth + 0.5) {
        return listWidth;
    }
    return boxWidth;
}
