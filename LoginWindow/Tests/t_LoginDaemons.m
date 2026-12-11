/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* After a login LoginWindow stops only the pasteboard server it started as
 * root; stopping the notification server too made LoginWindow fail with
 * "NSPortTimeoutException: method request - port was invalidated" as soon as
 * the session's apps took the focus (seen on NextBSD). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../LWLoginDaemons.m"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    PASS(LWReleasesLoginDaemon("gpbs"), "the pasteboard server is stopped");
    PASS(!LWReleasesLoginDaemon("gdnc"), "the notification server LoginWindow still uses stays");
    PASS(!LWReleasesLoginDaemon("dbus-daemon"), "the message bus stays");
    PASS(!LWReleasesLoginDaemon("gpbs2"), "only that exact name");
    PASS(!LWReleasesLoginDaemon(NULL), "no name, nothing stopped");

    PASS([[LWLoginWindowDefaults() objectForKey:@"GSLogWorkspaceTimeout"] boolValue],
         "a lost notification server is logged, it does not end LoginWindow");

    [arp drain];
    return 0;
}
