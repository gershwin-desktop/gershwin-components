/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBuildEnvironment.h"

@implementation GWBuildEnvironment

+ (NSDictionary *)processEnvironment
{
    return [self environment:[[NSProcessInfo processInfo] environment]
          withLibrariesBelow:@"/"];
}

/* Variables rather than make arguments: an argument would replace what a
   project's makefile sets itself. */
+ (NSDictionary *)environment:(NSDictionary *)environment
          withLibrariesBelow:(NSString *)root
{
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:environment];
    /* Where some BSDs keep X11 and what builds on it, cairo among it, outside
       the folders GNUstep Make names. */
    for (NSString *x11 in @[ @"usr/X11", @"usr/X11R6" ]) {
        NSString *prefix = [root stringByAppendingPathComponent:x11];
        NSDictionary *folders = @{
            @"LIBRARY_PATH": [prefix stringByAppendingPathComponent:@"lib"],
            @"CPATH": [prefix stringByAppendingPathComponent:@"include"],
            @"PKG_CONFIG_PATH": [prefix stringByAppendingPathComponent:@"lib/pkgconfig"]
        };
        for (NSString *variable in folders) {
            NSString *folder = [folders objectForKey:variable];
            BOOL isDirectory = NO;
            if (![[NSFileManager defaultManager] fileExistsAtPath:folder
                                                      isDirectory:&isDirectory] || !isDirectory) {
                continue;
            }
            NSString *set = [result objectForKey:variable];
            [result setObject:([set length] > 0
                                  ? [NSString stringWithFormat:@"%@:%@", set, folder]
                                  : folder)
                       forKey:variable];
        }
    }
    return result;
}

@end
