/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Opens the list with the real programs, to look at it and use it: run it
 * with DISPLAY set.  Says on the terminal what the window asks for.
 */

#import <AppKit/AppKit.h>
#import "BTListController.h"

@interface ShowList : NSObject <BTListControllerDelegate>
@end

@implementation ShowList

- (void)listController:(BTListController *)controller install:(BTCatalogEntry *)entry
{
    (void)controller;
    printf("install %s\n", [[entry identifier] UTF8String]);
    fflush(stdout);
}

- (void)listControllerOpenFile:(BTListController *)controller
{
    (void)controller;
    printf("open a file\n");
    fflush(stdout);
}

- (void)listControllerDidClose:(BTListController *)controller
{
    (void)controller;
    printf("closed\n");
    [NSApp terminate:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    BTListController *controller = [[BTListController alloc] initWithSizeFinder:nil];
    [controller setDelegate:self];
    [controller showWindow];
}

@end

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp setDelegate:(id)[[ShowList alloc] init]];
    [NSApp run];
    [pool release];
    return 0;
}
