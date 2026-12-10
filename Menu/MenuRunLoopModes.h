/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/NSApplication.h>

/* The run loop modes Menu serves its ports and timers in.
 *
 * GNUstep's NSRunLoop treats NSRunLoopCommonModes as an ordinary mode name
 * that no loop ever runs, so a port added for it is never read. Menu has to
 * answer applications while one of its own menus is open (the run loop is
 * then in NSEventTrackingRunLoopMode): an application that asks Menu for
 * something at startup otherwise blocks until the menu closes. */
static inline NSArray<NSRunLoopMode> *MenuRunLoopModes(void)
{
    return @[NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode];
}

/* Adds the modes to the connection's request modes rather than its port to
 * the run loop: connections that clients open to it inherit the request
 * modes, while a port added by hand would serve only the first one. */
static inline void MenuServeConnectionInMenuModes(NSConnection *connection)
{
    for (NSRunLoopMode mode in MenuRunLoopModes()) {
        [connection addRequestMode:mode];
    }
}

static inline void MenuAddTimerToRunLoop(NSTimer *timer, NSRunLoop *runLoop)
{
    for (NSRunLoopMode mode in MenuRunLoopModes()) {
        [runLoop addTimer:timer forMode:mode];
    }
}
