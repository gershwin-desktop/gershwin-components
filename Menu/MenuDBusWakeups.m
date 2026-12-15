/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuDBusWakeups.h"

/* A wakeup the moment the socket is watched again would come on the next
   pass of the run loop while libdbus holds buffered data, spinning the
   processor; 0.1 s keeps menu updates prompt. */
const NSTimeInterval MenuDBusRearmDelay = 0.1;
const NSTimeInterval MenuDBusLongestQuiet = 2.0;
const NSTimeInterval MenuDBusPollInterval = 2.0;

/* Wakeups without messages that are taken as they come before waits grow. */
static const NSUInteger MenuDBusEmptyWakeupsBeforeBackoff = 3;

MenuDBusWakeups MenuDBusWakeupsStart(MenuDBusSource source)
{
    MenuDBusWakeups w = { source, 0, 0 };
    return w;
}

BOOL MenuDBusWakeupsShouldHandle(MenuDBusWakeups *w, NSTimeInterval now,
                                 NSTimeInterval *rearmAfter)
{
    if (now < w->quietUntil) {
        if (rearmAfter) {
            *rearmAfter = w->quietUntil - now;
        }
        return NO;
    }
    return YES;
}

NSTimeInterval MenuDBusWakeupsHandled(MenuDBusWakeups *w, NSTimeInterval now,
                                      BOOL gotMessages)
{
    if (gotMessages) {
        w->emptyWakeups = 0;
        w->quietUntil = 0;
        return MenuDBusRearmDelay;
    }
    w->emptyWakeups++;
    if (w->emptyWakeups > MenuDBusEmptyWakeupsBeforeBackoff) {
        /* 0.1, 0.2, 0.4 ... up to the longest wait; the shift is capped
           because the count grows for as long as the socket stays ready. */
        NSUInteger shift = w->emptyWakeups - MenuDBusEmptyWakeupsBeforeBackoff;
        if (shift > 8) {
            shift = 8;
        }
        NSTimeInterval wait = MIN(MenuDBusRearmDelay * (double)(1UL << shift),
                                  MenuDBusLongestQuiet);
        w->quietUntil = now + wait;
    }
    return MAX(MenuDBusRearmDelay, w->quietUntil - now);
}

void MenuDBusWakeupsSocketFailed(MenuDBusWakeups *w)
{
    w->source = MenuDBusSourcePolling;
    w->emptyWakeups = 0;
    w->quietUntil = 0;
}

NSString *MenuDBusSourceName(MenuDBusSource source)
{
    switch (source) {
    case MenuDBusSourceNone:
        return @"none";
    case MenuDBusSourceWatchingSocket:
        return @"watching socket";
    case MenuDBusSourcePolling:
        return @"polling";
    }
    return @"unknown";
}
