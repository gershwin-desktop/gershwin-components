/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the search under the menu bar lists and how; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ActionSearchRules.h"

static NSArray *Rows(NSIndexSet *set)
{
    NSMutableArray *rows = [NSMutableArray array];
    [set enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        [rows addObject:[NSNumber numberWithUnsignedInteger:index]];
    }];
    return rows;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("separators");
    {
        NSArray *groups = [NSArray arrayWithObjects:@"menu", @"menu", @"menu", nil];
        NSArray *tops = [NSArray arrayWithObjects:@"File", @"File", @"File", nil];
        PASS([ActionSearchSeparatorRows(groups, tops) count] == 0,
             "results of one top-level menu stand together, the first one too");

        tops = [NSArray arrayWithObjects:@"Go To", @"Go To", @"Go Back", nil];
        PASS_EQUAL(Rows(ActionSearchSeparatorRows(groups, tops)),
                   [NSArray arrayWithObject:[NSNumber numberWithInt:2]],
                   "top-level menus are told apart by their whole names, spaces and all");

        groups = [NSArray arrayWithObjects:@"menu", @"app", @"command", @"command", @"path", nil];
        tops = [NSArray arrayWithObjects:@"File", @"", @"", @"", @"", nil];
        NSArray *wanted = [NSArray arrayWithObjects:[NSNumber numberWithInt:1],
                           [NSNumber numberWithInt:2], [NSNumber numberWithInt:4], nil];
        PASS_EQUAL(Rows(ActionSearchSeparatorRows(groups, tops)), wanted,
                   "groups are separated, the items of one group are not");

        PASS([ActionSearchSeparatorRows([NSArray array], [NSArray array]) count] == 0
                 && [ActionSearchSeparatorRows([NSArray arrayWithObject:@"menu"],
                                               [NSArray arrayWithObject:@"File"]) count] == 0,
             "no separator in an empty or one-row list");
    }
    END_SET("separators");

    [pool release];
    return 0;
}
