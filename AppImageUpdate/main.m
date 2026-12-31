/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "AUApplication.h"

int main(int argc, const char **argv)
{
    @autoreleasepool {
        NSApplication *application = [NSApplication sharedApplication];
        static AUApplication *delegate = nil;
        delegate = [[AUApplication alloc] init];
        [application setDelegate:(id)delegate];
        [application run];
    }
    return 0;
}
