/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWBuildOutput.h"
#import "GWBuildOutput.m"

int
main(void)
{
    @autoreleasepool {
        PASS([GWBuildOutput percentInOutput:@"[  0%] Building CXX object a.o\n"] == 0,
             "the percentage a makefile of CMake prints is read");
        PASS([GWBuildOutput percentInOutput:@"[ 41%] Building a.o\n[ 42%] Building b.o\n"] == 42,
             "the last one counts");
        PASS([GWBuildOutput percentInOutput:@"[30/120] Building a.o\n"] == 25,
             "steps of Ninja are turned into a percentage");
        PASS([GWBuildOutput percentInOutput:@" Compiling file main.m ...\n"] == -1,
             "other output says nothing");
        PASS([GWBuildOutput percentInOutput:@"array[3/0] x[50%] = 1\n"] == -1,
             "brackets inside a line are no progress");
    }
    return 0;
}
