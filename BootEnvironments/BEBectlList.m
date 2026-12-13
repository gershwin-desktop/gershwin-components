/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "BEBectlList.h"

NSString *const BENameKey = @"name";
NSString *const BEStatusKey = @"status";
NSString *const BEMountPointKey = @"mountPoint";
NSString *const BESizeKey = @"size";
NSString *const BECreatedKey = @"created";
NSString *const BERunningKey = @"running";
NSString *const BENextKey = @"next";

static NSString *BEStatusText(BOOL running, BOOL next)
{
    if (running && next) {
        return PPLocalizedStringForClass(@"Active Now and on Restart", NSClassFromString(@"BootConfigController"));
    }
    if (running) {
        return PPLocalizedStringForClass(@"Active Now", NSClassFromString(@"BootConfigController"));
    }
    if (next) {
        return PPLocalizedStringForClass(@"Active on Restart", NSClassFromString(@"BootConfigController"));
    }
    return @"";
}

NSArray *BEParseBectlList(NSString *output)
{
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@"\t"];
        if ([fields count] < 5 || [[fields objectAtIndex:0] length] == 0) {
            continue;
        }
        NSString *flags = [fields objectAtIndex:1];
        BOOL running = [flags rangeOfString:@"N"].location != NSNotFound;
        BOOL next = [flags rangeOfString:@"R"].location != NSNotFound;
        NSString *mountPoint = [fields objectAtIndex:2];
        if ([mountPoint isEqualToString:@"-"]) {
            mountPoint = @"";
        }
        [rows addObject:@{
            BENameKey: [fields objectAtIndex:0],
            BEStatusKey: BEStatusText(running, next),
            BEMountPointKey: mountPoint,
            BESizeKey: [fields objectAtIndex:3],
            BECreatedKey: [fields objectAtIndex:4],
            BERunningKey: @(running),
            BENextKey: @(next)
        }];
    }
    return rows;
}
