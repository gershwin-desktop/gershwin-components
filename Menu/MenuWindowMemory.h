/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Windows remembered for a while: one whose menus could not be had is not
 * asked again at once, since asking costs round trips to the X server and
 * the application, and asking in a loop would spin.  After the lifetime the
 * window may have got menus, so it is forgotten.  At most `capacity`
 * windows are kept; windows that are never asked about again would
 * otherwise stay forever.  Times are reference date seconds, so tests can
 * pass their own. */
@interface MenuWindowMemory : NSObject

- (instancetype)initWithLifetime:(NSTimeInterval)lifetime capacity:(NSUInteger)capacity;

@property (nonatomic, readonly) NSTimeInterval lifetime;
@property (nonatomic, readonly) NSUInteger count;

/* Remembers window from now on; the oldest goes when full. */
- (void)rememberWindow:(unsigned long)window at:(NSTimeInterval)now;
/* Whether window is remembered at now; forgets it once its time is up. */
- (BOOL)remembersWindow:(unsigned long)window at:(NSTimeInterval)now;
- (void)forgetWindow:(unsigned long)window;
/* Forgets the windows whose time is up. */
- (void)forgetExpiredAt:(NSTimeInterval)now;

@end
