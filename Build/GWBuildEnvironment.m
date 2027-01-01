/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBuildEnvironment.h"

@implementation GWBuildEnvironment

+ (NSDictionary *)processEnvironment
{
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:
        [self environment:[[NSProcessInfo processInfo] environment]
       withLibrariesBelow:@"/"]];
    /* For build scripts a makefile runs, which do not see make's -j. */
    NSString *jobs = [NSString stringWithFormat:@"%lu", (unsigned long)[self jobs]];
    for (NSString *variable in @[ @"JOBS", @"CMAKE_BUILD_PARALLEL_LEVEL" ]) {
        if ([result objectForKey:variable] == nil) {
            [result setObject:jobs forKey:variable];
        }
    }
    return result;
}

+ (NSUInteger)jobsForProcessors:(NSUInteger)processors
                         memory:(unsigned long long)bytes
{
    NSUInteger jobs = processors > 1 ? processors - 1 : 1;
    NSUInteger fit = (NSUInteger)(bytes / (2ULL * 1024 * 1024 * 1024));
    return MAX((NSUInteger)1, MIN(jobs, fit));
}

+ (NSUInteger)jobs
{
    NSProcessInfo *info = [NSProcessInfo processInfo];
    return [self jobsForProcessors:[info activeProcessorCount]
                            memory:[info physicalMemory]];
}

+ (NSArray *)shellArgumentsForCleanBuildWithMake:(NSString *)make
                                       arguments:(NSArray *)arguments
                                            jobs:(NSUInteger)jobs
{
    /* -j comes first, so a -j among the arguments replaces it; exec, so that
       canceling reaches make itself. */
    NSString *script = [NSString stringWithFormat:
        @"\"$0\" \"$@\" clean || exit; exec \"$0\" -j%lu \"$@\" all", (unsigned long)jobs];
    return [[NSArray arrayWithObjects:@"-c", script, make, nil]
        arrayByAddingObjectsFromArray:arguments];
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
