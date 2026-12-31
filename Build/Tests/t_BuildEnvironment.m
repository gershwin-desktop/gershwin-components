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
    }
    return 0;
}
