/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Windows Menu does not ask for menus again for a while; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuWindowMemory.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuWindowMemory");
    {
        MenuWindowMemory *m = [[MenuWindowMemory alloc] initWithLifetime:30 capacity:3];
        PASS(![m remembersWindow:0x10 at:0], "an unknown window is not remembered");
        [m rememberWindow:0x10 at:100];
        PASS([m remembersWindow:0x10 at:100] && [m remembersWindow:0x10 at:129.9],
             "a window is remembered for its lifetime");
        PASS(![m remembersWindow:0x10 at:130] && m.count == 0,
             "and forgotten once its time is up");
        [m rememberWindow:0x10 at:100];
        [m rememberWindow:0x10 at:120];
        PASS([m remembersWindow:0x10 at:140], "remembering again starts its time anew");
        [m forgetWindow:0x10];
        PASS(![m remembersWindow:0x10 at:140], "a window can be forgotten at once");

        [m rememberWindow:1 at:10];
        [m rememberWindow:2 at:5];
        [m rememberWindow:3 at:20];
        [m rememberWindow:4 at:21];
        PASS(m.count == 3 && ![m remembersWindow:2 at:21] && [m remembersWindow:1 at:21]
                 && [m remembersWindow:4 at:21],
             "when full, the window remembered longest ago goes");
        [m rememberWindow:3 at:22];
        PASS(m.count == 3, "remembering a known window again does not make room");
        [m forgetExpiredAt:45];
        PASS(m.count == 2 && ![m remembersWindow:1 at:45] && [m remembersWindow:3 at:45],
             "windows whose time is up are forgotten together");
        PASS(m.lifetime == 30, "the lifetime is kept");
        [m release];
    }
    END_SET("MenuWindowMemory");
    [pool release];
    return 0;
}
