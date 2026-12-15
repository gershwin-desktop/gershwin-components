/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How Menu paces its looks at the D-Bus socket, and that polling takes
   over when the socket can no longer be watched; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuDBusWakeups.h"

static BOOL Near(NSTimeInterval a, NSTimeInterval b)
{
    return fabs(a - b) < 0.0001;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuDBusWakeups");
    {
        MenuDBusWakeups w = MenuDBusWakeupsStart(MenuDBusSourceWatchingSocket);
        NSTimeInterval rearm = -1;
        PASS(w.source == MenuDBusSourceWatchingSocket && MenuDBusWakeupsShouldHandle(&w, 100, &rearm),
             "a first wakeup is handled");
        PASS(Near(MenuDBusWakeupsHandled(&w, 100, YES), MenuDBusRearmDelay),
             "after messages the socket is watched again shortly");

        PASS(Near(MenuDBusWakeupsHandled(&w, 100, NO), MenuDBusRearmDelay)
                 && Near(MenuDBusWakeupsHandled(&w, 100, NO), MenuDBusRearmDelay)
                 && Near(MenuDBusWakeupsHandled(&w, 100, NO), MenuDBusRearmDelay),
             "three wakeups without messages do not wait longer");
        PASS(Near(MenuDBusWakeupsHandled(&w, 100, NO), 0.2), "the fourth waits 0.2 s");
        PASS(!MenuDBusWakeupsShouldHandle(&w, 100.1, &rearm) && Near(rearm, 0.1),
             "a wakeup within the wait is not handled, and looks again when it ends");
        PASS(MenuDBusWakeupsShouldHandle(&w, 100.2, &rearm), "one after it is");
        PASS(Near(MenuDBusWakeupsHandled(&w, 100.2, NO), 0.4), "the waits double");
        for (int i = 0; i < 100; i++) {
            MenuDBusWakeupsHandled(&w, 200, NO);
        }
        PASS(Near(MenuDBusWakeupsHandled(&w, 300, NO), MenuDBusLongestQuiet),
             "and never grow past the longest wait, however many come");
        PASS(Near(MenuDBusWakeupsHandled(&w, 301, YES), MenuDBusRearmDelay)
                 && w.emptyWakeups == 0 && w.quietUntil == 0,
             "messages end the waiting");

        MenuDBusWakeupsHandled(&w, 400, NO);
        MenuDBusWakeupsHandled(&w, 400, NO);
        MenuDBusWakeupsHandled(&w, 400, NO);
        MenuDBusWakeupsHandled(&w, 400, NO);
        MenuDBusWakeupsSocketFailed(&w);
        PASS(w.source == MenuDBusSourcePolling && w.emptyWakeups == 0
                 && MenuDBusWakeupsShouldHandle(&w, 400, &rearm),
             "a socket that cannot be watched again hands over to polling, without a wait");
        PASS([MenuDBusSourceName(MenuDBusSourcePolling) isEqualToString:@"polling"]
                 && [MenuDBusSourceName(MenuDBusSourceWatchingSocket) isEqualToString:@"watching socket"],
             "sources have names for the log");
        PASS(MenuDBusWakeupsStart(MenuDBusSourceNone).source == MenuDBusSourceNone,
             "without a connection there is no source");
    }
    END_SET("MenuDBusWakeups");
    [pool release];
    return 0;
}
