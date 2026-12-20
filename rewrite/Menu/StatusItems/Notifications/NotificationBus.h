/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class GWNotificationCenter;

/**
 * org.freedesktop.Notifications on the session bus.  It owns a connection
 * of its own and a thread that serves it, so a busy menu bar does not hold
 * up a client's Notify call; everything that touches the center is handed
 * to the main thread.
 */
@interface GWNotificationBus : NSObject

- (instancetype)initWithCenter:(GWNotificationCenter *)center;

/** Takes the name.  NO, with the reason in error, when there is no session
    bus or another notification daemon already owns the name; it is never
    taken over from one. */
- (BOOL)start:(NSString **)error;
- (void)stop;

- (void)sendClosedForIdentifier:(uint32_t)identifier reason:(uint32_t)reason;
- (void)sendActionKey:(NSString *)key forIdentifier:(uint32_t)identifier;

@end
