/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLaunchArguments.h"

NSArray *BTLaunchArguments(NSArray *arguments, BTPrefix *prefix)
{
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger count = [arguments count];
    for (NSUInteger i = 0; i < count; i++) {
        NSString *argument = [arguments objectAtIndex:i];
        if ([argument isEqual:@"-GSFilePath"] || [argument isEqual:@"-GSTempPath"]) {
            if (i + 1 < count) {
                [result addObject:[prefix windowsPathForPath:[arguments objectAtIndex:++i]]];
            }
        } else if ([argument isEqual:@"-GSOpenURL"]) {
            if (i + 1 < count) {
                [result addObject:[arguments objectAtIndex:++i]];
            }
        } else if ([argument isEqual:@"-autolaunch"] || [argument hasPrefix:@"-GS"]
                   || [argument hasPrefix:@"-NS"]) {
            i++;
        } else if ([argument isAbsolutePath]
                   && [[NSFileManager defaultManager] fileExistsAtPath:argument]) {
            [result addObject:[prefix windowsPathForPath:argument]];
        } else {
            [result addObject:argument];
        }
    }
    return result;
}
