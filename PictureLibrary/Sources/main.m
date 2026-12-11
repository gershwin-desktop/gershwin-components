/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "PLAppDelegate.h"

// NSApplication does not keep its delegate
static PLAppDelegate *appDelegate;

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        appDelegate = [[PLAppDelegate alloc] init];
        [NSApp setDelegate:appDelegate];
    }
    return NSApplicationMain(argc, argv);
}
