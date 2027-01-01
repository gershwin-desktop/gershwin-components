/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_BTLinuxLayer.m - what Wine needs of the Linux compatibility: its /proc
   and no library, and that Linux x86_64 needs nothing at all. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BTLinuxLayer.h"
#include <unistd.h>

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *files = [NSFileManager defaultManager];

    START_SET("the /proc of Linux programs")
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_BTLinuxLayer-%d", getpid()]];
        [files removeItemAtPath:root error:NULL];
        PASS(!BTLinuxLayerHasProc(root), "a folder that is not there has none");
        [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"proc"]
             withIntermediateDirectories:YES attributes:nil error:NULL];
        PASS(!BTLinuxLayerHasProc(root), "an empty mount point is none");
        [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"proc/self/fd"]
             withIntermediateDirectories:YES attributes:nil error:NULL];
        PASS(BTLinuxLayerHasProc(root), "with the descriptors of a process it is one");
        [files removeItemAtPath:root error:NULL];
    END_SET("the /proc of Linux programs")

    START_SET("where programs are loaded")
        PASS(BTLinuxLayerPIEBaseCollides(0x1021000ULL), "the kernel's default base hits Wine's reservation");
        PASS(!BTLinuxLayerPIEBaseCollides(0x555555554000ULL), "the base Linux uses is clear of it");
    END_SET("where programs are loaded")

#if defined(__linux__) && defined(__x86_64__)
    START_SET("Linux x86_64")
        PASS(BTLinuxLayerProblem() == nil, "runs Wine as it is");
        PASS(BTLinuxLayerRoot() == nil, "and has no Linux compatibility to ask");
        PASS([BTLinuxLayerPreparation() count] == 0, "nothing is to be prepared");
        PASS(BTLinuxLayerRuns32BitPrograms(), "32-bit programs run");
    END_SET("Linux x86_64")
#endif

    [pool release];
    return 0;
}
