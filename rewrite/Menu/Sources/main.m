/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBBarController.h"
#import "MenuInspector.h"
#include <X11/Xlib.h>

/* Starts the bar and answers the inspector of the A/B suite. */
@interface MBAppDelegate : NSObject <NSApplicationDelegate, MenuInspectorSource>
@property (nonatomic, strong) MBBarController *bar;
@end

@implementation MBAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    self.bar = [[MBBarController alloc] init];
    [self.bar showBar];
    [[MenuInspector sharedInspector] startWithSource:self];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return NO;
}

- (NSDictionary *)inspectorBarState
{
    return @{@"implementation": @"MenuNext", @"shows": @"nothing", @"window": @0,
             @"pid": @0, @"applicationName": @""};
}

- (NSMenu *)inspectorShownMenu
{
    return nil;
}

- (NSArray *)inspectorExtras
{
    return @[];
}

- (NSRect)inspectorBarFrame
{
    return [self.bar.window frame];
}

@end

int main(int argc, const char *argv[])
{
    (void)argc;
    (void)argv;
    /* The X thread of the later slices has a connection of its own. */
    if (!XInitThreads()) {
        fprintf(stderr, "MenuNext: no X11 thread support\n");
        return 1;
    }
    @autoreleasepool {
        /* The name every desktop program knows the menu server by: the
           theme's menu client stays out of the process called Menu, and the
           user's settings are read from the same defaults domain as the old
           Menu's.  Set before anything reads the defaults or loads bundles. */
        [[NSProcessInfo processInfo] setProcessName:@"Menu"];
        NSApplication *app = [NSApplication sharedApplication];
        MBAppDelegate *delegate = [[MBAppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
