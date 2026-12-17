/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuLaunch.h"

BOOL MenuLaunchProcess(NSArray *argv)
{
    if ([argv count] == 0) {
        return NO;
    }
    @try {
        NSTask *task = [NSTask launchedTaskWithLaunchPath:[argv objectAtIndex:0]
                                                arguments:[argv subarrayWithRange:
                                                              NSMakeRange(1, [argv count] - 1)]];
        return task != nil;
    } @catch (NSException *exception) {
        NSLog(@"Menu: %@ did not start: %@", [argv objectAtIndex:0], [exception reason]);
        return NO;
    }
}
