/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "STAppDelegate.h"

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        STAppDelegate *delegate = [[STAppDelegate alloc] init];
        [NSApp setDelegate:(id)delegate];
        [NSApp run];
    }
    return 0;
}
