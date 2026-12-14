/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BEBectlList.h"

NSString *const BEBectlPath = @"/sbin/bectl";

NSString *const BENameKey = @"name";
NSString *const BEStatusKey = @"status";
NSString *const BEMountPointKey = @"mountPoint";
NSString *const BESizeKey = @"size";
NSString *const BECreatedKey = @"created";
NSString *const BERunningKey = @"running";
NSString *const BENextKey = @"next";
NSString *const BEOnceKey = @"once";
NSString *const BEMadeByKey = @"madeBy";

/* What the list says about a boot environment.  While another one is set to
   start once, the one that is otherwise active starts only after that, so it
   is the usual startup rather than the next one. */
static NSString *BEStatusText(BOOL running, BOOL next, BOOL once, BOOL onceElsewhere)
{
    NSString *startup = @"";
    if (once) {
        startup = @"starts next, once";
    } else if (next) {
        startup = onceElsewhere ? @"usual startup" : @"starts next";
    }
    if (running) {
        return [startup length] > 0 ? [@"Running, " stringByAppendingString:startup] : @"Running";
    }
    if ([startup length] == 0) {
        return startup;
    }
    return [[[startup substringToIndex:1] uppercaseString] stringByAppendingString:[startup substringFromIndex:1]];
}

BOOL BEIsNextBSDVersionName(NSString *name)
{
    static NSRegularExpression *pattern = nil;
    if (pattern == nil) {
        pattern = [[NSRegularExpression alloc]
            initWithPattern:@"^(?:default|(?:NextBSD-)?[0-9]+\\.[0-9]+\\.[0-9]+-[0-9]+(?:-[0-9]+)?)$"
                    options:0
                      error:NULL];
    }
    if (name == nil) {
        return NO;
    }
    return [pattern numberOfMatchesInString:name options:0 range:NSMakeRange(0, [name length])] == 1;
}

NSArray *BEParseBectlList(NSString *output)
{
    NSMutableArray *lines = [NSMutableArray array];
    BOOL anyOnce = NO;
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSArray *fields = [line componentsSeparatedByString:@"\t"];
        if ([fields count] < 5 || [[fields objectAtIndex:0] length] == 0) {
            continue;
        }
        [lines addObject:fields];
        if ([[fields objectAtIndex:1] rangeOfString:@"T"].location != NSNotFound) {
            anyOnce = YES;
        }
    }

    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *fields in lines) {
        NSString *name = [fields objectAtIndex:0];
        NSString *flags = [fields objectAtIndex:1];
        BOOL running = [flags rangeOfString:@"N"].location != NSNotFound;
        BOOL next = [flags rangeOfString:@"R"].location != NSNotFound;
        BOOL once = [flags rangeOfString:@"T"].location != NSNotFound;
        NSString *mountPoint = [fields objectAtIndex:2];
        if ([mountPoint isEqualToString:@"-"]) {
            mountPoint = @"";
        }
        [rows addObject:@{
            BENameKey: name,
            BEStatusKey: BEStatusText(running, next, once, anyOnce && !once),
            BEMountPointKey: mountPoint,
            BESizeKey: [fields objectAtIndex:3],
            BECreatedKey: [fields objectAtIndex:4],
            BERunningKey: @(running),
            BENextKey: @(next),
            BEOnceKey: @(once),
            BEMadeByKey: BEIsNextBSDVersionName(name) ? @"NextBSD" : @""
        }];
    }
    return rows;
}
