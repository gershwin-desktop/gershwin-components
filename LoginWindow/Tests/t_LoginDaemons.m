/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* LoginWindow survives losing its notification server: stopping it after a
 * login made LoginWindow fail with "NSPortTimeoutException: method request -
 * port was invalidated" as soon as the session's apps took the focus (seen
 * on NextBSD).  LoginWindow no longer stops its servers; should one go
 * away anyway, the failure is logged. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../LWLoginDaemons.m"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    PASS([[LWLoginWindowDefaults() objectForKey:@"GSLogWorkspaceTimeout"] boolValue],
         "a lost notification server is logged, it does not end LoginWindow");

    [arp drain];
    return 0;
}
