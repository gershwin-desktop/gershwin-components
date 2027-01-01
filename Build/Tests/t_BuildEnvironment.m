/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWBuildEnvironment.m"

int main(void)
{
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [[NSProcessInfo processInfo] globallyUniqueString]];
        NSString *lib = [root stringByAppendingPathComponent:@"usr/X11/lib"];
        NSString *include = [root stringByAppendingPathComponent:@"usr/X11/include"];
        NSString *pc = [lib stringByAppendingPathComponent:@"pkgconfig"];
        NSDictionary *plain = @{ @"PATH": @"/bin" };

        PASS_EQUAL([GWBuildEnvironment environment:plain withLibrariesBelow:root],
                   plain, "a system without an X11 folder is left alone")

        [fm createDirectoryAtPath:pc withIntermediateDirectories:YES
                       attributes:nil error:NULL];
        [fm createDirectoryAtPath:include withIntermediateDirectories:YES
                       attributes:nil error:NULL];

        NSDictionary *made = [GWBuildEnvironment environment:plain
                                          withLibrariesBelow:root];
        PASS_EQUAL([made objectForKey:@"LIBRARY_PATH"], lib,
                   "the linker searches the X11 libraries")
        PASS_EQUAL([made objectForKey:@"CPATH"], include,
                   "the compiler searches the X11 headers")
        PASS_EQUAL([made objectForKey:@"PKG_CONFIG_PATH"], pc,
                   "pkg-config finds the X11 packages")
        PASS_EQUAL([made objectForKey:@"PATH"], @"/bin",
                   "the rest of the environment is kept")

        made = [GWBuildEnvironment environment:@{ @"LIBRARY_PATH": @"/own/lib" }
                            withLibrariesBelow:root];
        PASS_EQUAL([made objectForKey:@"LIBRARY_PATH"],
                   ([NSString stringWithFormat:@"/own/lib:%@", lib]),
                   "folders the user set are searched first")

        [fm removeItemAtPath:root error:NULL];

        unsigned long long gb = 1024ULL * 1024 * 1024;
        PASS([GWBuildEnvironment jobsForProcessors:8 memory:16 * gb] == 7,
             "one processor is left for the desktop");
        PASS([GWBuildEnvironment jobsForProcessors:8 memory:4 * gb] == 2,
             "a small memory limits the jobs");
        PASS([GWBuildEnvironment jobsForProcessors:1 memory:gb] == 1,
             "there is always one job");

        /* A stand-in make that writes down how it is called. */
        NSString *folder = [NSTemporaryDirectory()
            stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
        [fm createDirectoryAtPath:folder withIntermediateDirectories:YES
                       attributes:nil error:NULL];
        NSString *fake = [folder stringByAppendingPathComponent:@"make"];
        NSString *calls = [folder stringByAppendingPathComponent:@"calls"];
        [[NSString stringWithFormat:@"#!/bin/sh\necho \"$*\" >> '%@'\n", calls]
            writeToFile:fake atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [fm setAttributes:@{ NSFilePosixPermissions: @0755 } ofItemAtPath:fake error:NULL];
        NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/bin/sh"
            arguments:[GWBuildEnvironment shellArgumentsForCleanBuildWithMake:fake
                                                                   arguments:@[ @"-f", @"a b" ]
                                                                        jobs:3]];
        [task waitUntilExit];
        PASS_EQUAL([NSString stringWithContentsOfFile:calls encoding:NSUTF8StringEncoding error:NULL],
                   @"-f a b clean\n-j3 -f a b all\n",
                   "cleaning is done by itself, then the build runs in parallel")
        [fm removeItemAtPath:folder error:NULL];
    }
    return 0;
}
