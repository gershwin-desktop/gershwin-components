/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_BTLinuxLayer.m - which libraries a Linux root lacks for Wine, in the
   places Debian, Devuan and the Red Hat roots of the FreeBSD ports keep
   them, and that Linux x86_64 needs no root at all. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BTLinuxLayer.h"
#include <unistd.h>

static NSString *makeRoot(void)
{
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_BTLinuxLayer-%d", getpid()]];
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES
                                               attributes:nil error:NULL];
    return root;
}

static void put(NSString *root, NSString *path)
{
    NSString *full = [root stringByAppendingPathComponent:path];
    [[NSFileManager defaultManager] createDirectoryAtPath:[full stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"" writeToFile:full atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *files = [NSFileManager defaultManager];

    START_SET("the libraries of a Linux root")
        NSString *root = makeRoot();
        PASS_EQUAL(BTLinuxLayerMissingLibraries(root), BTLinuxLayerLibraries(), "an empty root lacks all of them");

        put(root, @"lib64/ld-linux-x86-64.so.2");
        put(root, @"lib/x86_64-linux-gnu/libc.so.6");
        put(root, @"usr/lib/x86_64-linux-gnu/libX11.so.6");
        PASS_EQUAL(BTLinuxLayerMissingLibraries(root), (@[@"libXext.so.6", @"libfreetype.so.6"]),
                   "a Devuan root without X11 extensions and FreeType names what is missing, in order");

        put(root, @"usr/lib64/libXext.so.6");
        [files createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"usr/lib64/libfreetype.so.6"]
                            pathContent:@"libfreetype.so.6.20.1"];
        PASS_EQUAL(BTLinuxLayerMissingLibraries(root), @[@"libfreetype.so.6"],
                   "a link that leads nowhere does not count");

        put(root, @"usr/lib64/libfreetype.so.6.20.1");
        PASS([BTLinuxLayerMissingLibraries(root) count] == 0, "lib64 of a Red Hat root counts too");
        [files removeItemAtPath:root error:NULL];
    END_SET("the libraries of a Linux root")

    START_SET("where programs are loaded")
        PASS(BTLinuxLayerPIEBaseCollides(0x1021000ULL), "the kernel's default base hits Wine's reservation");
        PASS(!BTLinuxLayerPIEBaseCollides(0x555555554000ULL), "the base Linux uses is clear of it");
    END_SET("where programs are loaded")

#if defined(__linux__) && defined(__x86_64__)
    START_SET("Linux x86_64")
        PASS(BTLinuxLayerProblem() == nil, "runs Wine as it is, without a Linux root");
        PASS(BTLinuxLayerRoot() == nil, "and has no Linux compatibility to ask");
        BOOL installs = YES;
        PASS([BTLinuxLayerPreparation(&installs) count] == 0 && !installs, "nothing is to be prepared");
        PASS(BTLinuxLayerRuns32BitPrograms(), "32-bit programs run");
    END_SET("Linux x86_64")
#endif

    [pool release];
    return 0;
}
