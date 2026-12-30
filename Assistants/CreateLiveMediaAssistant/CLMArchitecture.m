/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CLMArchitecture.h"
#include <sys/utsname.h>

static NSDictionary *CLMArchitectureSpellings(void)
{
    return @{
        @"x86_64": @"x86_64", @"amd64": @"x86_64",
        @"aarch64": @"aarch64", @"arm64": @"aarch64",
        @"i386": @"i386", @"i486": @"i386", @"i586": @"i386", @"i686": @"i386",
        @"arm": @"arm", @"armhf": @"arm", @"armv6l": @"arm", @"armv7": @"arm",
        @"armv7l": @"arm",
        @"riscv64": @"riscv64",
        @"ppc64": @"ppc64", @"ppc64le": @"ppc64le", @"ppc64el": @"ppc64le",
    };
}

NSString *CLMNormalizedArchitecture(NSString *machine)
{
    NSString *known = CLMArchitectureSpellings()[[machine lowercaseString]];
    return known ? known : machine;
}

NSString *CLMArchitectureOfImageName(NSString *name)
{
    // x86_64 holds a separator itself, so it is joined before splitting
    NSString *joined = [[name lowercaseString]
        stringByReplacingOccurrencesOfString:@"x86_64" withString:@"amd64"];
    joined = [joined stringByReplacingOccurrencesOfString:@"x86-64"
                                               withString:@"amd64"];
    NSCharacterSet *separators =
        [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    for (NSString *word in [joined componentsSeparatedByCharactersInSet:separators]) {
        NSString *architecture = CLMArchitectureSpellings()[word];
        if (architecture) {
            return architecture;
        }
    }
    return nil;
}

NSString *CLMMachineArchitecture(void)
{
    struct utsname names;
    if (uname(&names) < 0) {
        [NSException raise:NSInternalInconsistencyException format:@"uname failed"];
    }
    return CLMNormalizedArchitecture([NSString stringWithUTF8String:names.machine]);
}
