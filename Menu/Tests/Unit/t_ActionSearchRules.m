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

    START_SET("path completions");
    {
        NSDictionary *tree = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSArray arrayWithObjects:@"bin", @"usr", @"Users", nil], @"/",
            [NSArray arrayWithObjects:@"bin", @"lib", @"local", nil], @"/usr",
            nil];
        NSArray *(^contents)(NSString *) = ^NSArray *(NSString *folder) {
            return [tree objectForKey:folder] ?: [NSArray array];
        };
        NSArray *wanted = [NSArray arrayWithObjects:@"/usr/bin", @"/usr/lib", @"/usr/local", nil];
        PASS_EQUAL(ActionSearchPathCompletions(@"/usr/", contents), wanted,
                   "a path ending in a slash lists that folder");
        wanted = [NSArray arrayWithObjects:@"/usr", @"/Users", nil];
        PASS_EQUAL(ActionSearchPathCompletions(@"/us", contents), wanted,
                   "a path lists the entries of its folder starting with its last part, case ignored");
        PASS_EQUAL(ActionSearchPathCompletions(@"/usr", contents), [NSArray arrayWithObject:@"/usr"],
                   "a path naming a folder without the slash lists the folder among its neighbours");
        wanted = [NSArray arrayWithObjects:@"/usr/lib", @"/usr/local", nil];
        PASS_EQUAL(ActionSearchPathCompletions(@"/usr/l", contents), wanted,
                   "a path inside a folder completes there");
        PASS_EQUAL(ActionSearchPathCompletions(@"/", contents),
                   ([NSArray arrayWithObjects:@"/bin", @"/usr", @"/Users", nil]),
                   "the root folder lists its entries");
        PASS([ActionSearchPathCompletions(@"", contents) count] == 0, "an empty query completes to nothing");
    }
    END_SET("path completions");

    [pool release];
    return 0;
}
