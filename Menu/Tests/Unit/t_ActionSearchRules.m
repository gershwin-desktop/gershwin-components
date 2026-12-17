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

    START_SET("PATH commands");
    {
        /* A merged /usr: bin is a link to usr/bin. */
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_ActionSearchRules-%d", getpid()]];
        NSString *usrBin = [root stringByAppendingPathComponent:@"usr/bin"];
        NSString *bin = [root stringByAppendingPathComponent:@"bin"];
        NSString *local = [root stringByAppendingPathComponent:@"local"];
        [fm createDirectoryAtPath:usrBin withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createDirectoryAtPath:local withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createSymbolicLinkAtPath:bin withDestinationPath:usrBin error:NULL];
        NSDictionary *executable = [NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0755]
                                                               forKey:NSFilePosixPermissions];
        NSArray *names = [NSArray arrayWithObjects:@"openssl", @"open", @"TextEdit", @"other", nil];
        for (NSString *name in names) {
            [fm createFileAtPath:[usrBin stringByAppendingPathComponent:name]
                        contents:[@"#!/bin/sh\n" dataUsingEncoding:NSUTF8StringEncoding]
                      attributes:executable];
        }
        [fm createFileAtPath:[local stringByAppendingPathComponent:@"opener"]
                    contents:[NSData data] attributes:nil];
        [fm createFileAtPath:[local stringByAppendingPathComponent:@"open"]
                    contents:[@"#!/bin/sh\n" dataUsingEncoding:NSUTF8StringEncoding]
                  attributes:executable];
        [fm createDirectoryAtPath:[local stringByAppendingPathComponent:@"openfolder"]
      withIntermediateDirectories:YES attributes:nil error:NULL];

        NSArray *(^contents)(NSString *) = ^NSArray *(NSString *folder) {
            return [[fm contentsOfDirectoryAtPath:folder error:NULL]
                       sortedArrayUsingSelector:@selector(compare:)] ?: [NSArray array];
        };
        BOOL (^isCommand)(NSString *) = ^BOOL(NSString *file) {
            BOOL isDir = NO;
            return [fm isExecutableFileAtPath:file]
                && [fm fileExistsAtPath:file isDirectory:&isDir] && !isDir;
        };
        NSString *path = [NSString stringWithFormat:@"%@:%@:%@::", usrBin, bin, local];
        NSArray *found = ActionSearchPathCommands(path, @"open", nil, 15, contents, isCommand);
        NSArray *wanted = [NSArray arrayWithObjects:[usrBin stringByAppendingPathComponent:@"open"],
                           [usrBin stringByAppendingPathComponent:@"openssl"], nil];
        PASS_EQUAL(found, wanted,
                   "a command reached through two linked folders is listed once, the first folder's; "
                   "files that cannot run and folders are left out");
        found = ActionSearchPathCommands(path, @"o", nil, 1, contents, isCommand);
        PASS([found count] == 1, "no more commands than asked for");
        found = ActionSearchPathCommands(path, @"text", [NSArray arrayWithObject:@"TextEdit"],
                                         15, contents, isCommand);
        PASS([found count] == 0, "a name offered as an application is not offered again");
        [fm removeItemAtPath:root error:NULL];
    }
    END_SET("PATH commands");

    START_SET("box width");
    {
        /* At scale 2 a list fitting its rows is the box, its border of two
           units and a point of two units wider; shown at every key, it must
           not widen the box each time. */
        CGFloat box = 400;
        for (int key = 0; key < 5; key++) {
            box = ActionSearchBoxWidthForList(box, box + 2 + 2, 2, 2);
        }
        PASS(box == 400, "a list as wide as the box needs leaves the box at scale 2");
        PASS(ActionSearchBoxWidthForList(200, 202, 1, 1) == 200,
             "a list as wide as the box needs leaves the box at scale 1");
        PASS(ActionSearchBoxWidthForList(200, 393, 1, 1) == 393, "a wider list widens the box");
        PASS(ActionSearchBoxWidthForList(393, 250, 1, 1) == 393,
             "a narrower list leaves the box while results are shown");
    }
    END_SET("box width");

    [pool release];
    return 0;
}
