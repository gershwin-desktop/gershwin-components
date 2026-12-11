/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "SLAppDelegate.h"

// NSApplication does not keep its delegate
static SLAppDelegate *appDelegate;

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        // The first network request (radio, podcasts) sets GSTcpTune up on
        // a background thread, which reads the user defaults; saving a
        // default on the main thread at that moment deadlocks libs-base.
        // Setting the class up before any other thread runs avoids that.
        Class tcpTune = NSClassFromString(@"GSTcpTune");
        [tcpTune class];
        [NSApplication sharedApplication];
        appDelegate = [[SLAppDelegate alloc] init];
        [NSApp setDelegate:appDelegate];
    }
    return NSApplicationMain(argc, argv);
}
