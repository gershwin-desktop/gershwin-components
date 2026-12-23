/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* For memmem on Linux. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <string.h>
#import "BTLaunchArguments.h"

static NSArray *argumentsForDocument(NSString *path, NSDictionary *openArguments, BTPrefix *prefix)
{
    NSString *document = [prefix windowsPathForPath:path];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *argument in [openArguments objectForKey:[[path pathExtension] lowercaseString]] ?: @[@"%1"]) {
        [result addObject:[argument stringByReplacingOccurrencesOfString:@"%1" withString:document]];
    }
    return result;
}

NSArray *BTLaunchArguments(NSArray *arguments, NSDictionary *openArguments, BTPrefix *prefix)
{
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger count = [arguments count];
    for (NSUInteger i = 0; i < count; i++) {
        NSString *argument = [arguments objectAtIndex:i];
        if ([argument isEqual:@"-GSFilePath"] || [argument isEqual:@"-GSTempPath"]) {
            if (i + 1 < count) {
                [result addObjectsFromArray:argumentsForDocument([arguments objectAtIndex:++i], openArguments, prefix)];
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
            [result addObjectsFromArray:argumentsForDocument(argument, openArguments, prefix)];
        } else {
            [result addObject:argument];
        }
    }
    return result;
}

NSArray *BTNativeMenuArguments(NSString *programPath)
{
    /* The class is named in the program whether Qt is built in or a library
       beside it.  A program that has no such menu bar may not know the
       argument and take it for a file. */
    static const char className[] = "QMenuBar";
    NSData *program = [NSData dataWithContentsOfMappedFile:programPath];
    if (program == nil || memmem([program bytes], [program length], className, sizeof(className) - 1) == NULL) {
        return @[];
    }
    return @[@"-platform", @"windows:menus=native"];
}
