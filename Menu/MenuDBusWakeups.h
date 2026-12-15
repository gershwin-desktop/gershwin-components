/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How Menu hears of D-Bus traffic.  The connection's socket is watched
 * through a file handle; libdbus keeps data buffered, so the socket often
 * reads as ready with no message behind it, and each wakeup without
 * messages makes the next look wait longer.  Should the handle fail, Menu
 * looks every few seconds instead, as it does when no socket is known. */

typedef NS_ENUM(NSInteger, MenuDBusSource) {
    /* Not connected yet, or no connection could be made. */
    MenuDBusSourceNone,
    /* The socket is watched through a file handle. */
    MenuDBusSourceWatchingSocket,
    /* Pending messages are looked for on a timer. */
    MenuDBusSourcePolling,
};

typedef struct {
    MenuDBusSource source;
    /* Wakeups in a row that found no message. */
    NSUInteger emptyWakeups;
    /* Until then a wakeup handles nothing (reference date seconds, 0 for none). */
    NSTimeInterval quietUntil;
} MenuDBusWakeups;

/* Seconds between two looks at the socket, and the longest wait after
   wakeups without messages. */
extern const NSTimeInterval MenuDBusRearmDelay;
extern const NSTimeInterval MenuDBusLongestQuiet;
/* Seconds between two looks while polling. */
extern const NSTimeInterval MenuDBusPollInterval;

MenuDBusWakeups MenuDBusWakeupsStart(MenuDBusSource source);

/* The socket woke Menu at now.  Returns YES to handle messages; NO means
   wait: *rearmAfter is how long until the socket is watched again. */
BOOL MenuDBusWakeupsShouldHandle(MenuDBusWakeups *w, NSTimeInterval now,
                                 NSTimeInterval *rearmAfter);

/* Messages were handled at now; gotMessages: there were any.  Returns how
   long until the socket is watched again. */
NSTimeInterval MenuDBusWakeupsHandled(MenuDBusWakeups *w, NSTimeInterval now,
                                      BOOL gotMessages);

/* The file handle could not be watched again: polling takes over. */
void MenuDBusWakeupsSocketFailed(MenuDBusWakeups *w);

NSString *MenuDBusSourceName(MenuDBusSource source);
