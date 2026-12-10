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

static inline void MenuAddPortToRunLoop(NSPort *port, NSRunLoop *runLoop)
{
    for (NSRunLoopMode mode in MenuRunLoopModes()) {
        [runLoop addPort:port forMode:mode];
    }
}

static inline void MenuRemovePortFromRunLoop(NSPort *port, NSRunLoop *runLoop)
{
    for (NSRunLoopMode mode in MenuRunLoopModes()) {
        [runLoop removePort:port forMode:mode];
    }
}

static inline void MenuAddTimerToRunLoop(NSTimer *timer, NSRunLoop *runLoop)
{
    for (NSRunLoopMode mode in MenuRunLoopModes()) {
        [runLoop addTimer:timer forMode:mode];
    }
}
