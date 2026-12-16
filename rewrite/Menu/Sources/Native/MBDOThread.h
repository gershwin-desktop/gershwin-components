/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The one thread of MenuNext that talks Distributed Objects
 * (ARCHITECTURE.md section 2).  GNUstep keeps a connection per thread and
 * tears it down when the thread ends, which crashed the old Menu when the
 * program at the other end had died meanwhile (S07); so this thread never
 * ends.  It owns the server connection (its receive port is in this
 * thread's run loop, never in the main thread's, Q107) and every
 * connection to a client, and runs the blocks it is given one after
 * another (Q113, Q122).  A request that waits for an answer runs here with
 * the bound of MBDOThreadTimeout, so a hung program delays the requests
 * queued after it by at most that, and never the main thread. */

/* Request and reply timeout of every connection this thread makes. */
extern const NSTimeInterval MBDOThreadTimeout;

@interface MBDOThread : NSObject

/* Starts the thread; returns once its run loop runs. */
- (instancetype)init;

/* Runs block on the thread, after the blocks given before it, in an
   autorelease pool of its own.  Returns at once; callable from any
   thread. */
- (void)perform:(void (^)(void))block;

/* Runs block on the thread after delay seconds (the thread's own timers,
   listed in ARCHITECTURE.md section 7). */
- (void)perform:(void (^)(void))block afterDelay:(NSTimeInterval)delay;

/* Serves root under name from this thread: registers at once, retries a
   failed registration at 2, 4, 8, 16 and then every 30 s (Q106), and
   checks every 30 s that the name still leads here, registering again when
   a name server restart lost it (Q105).  registered, if given, runs on the
   main thread after each successful registration.  Once per name: the
   native protocol's server and the media control service (S9) are both
   served here (Q355). */
- (void)serve:(id)root name:(NSString *)name registered:(void (^)(void))registered;

/* Runs the name checks of serve: now instead of when their timers are due
   (for the tests). */
- (void)checkNameNow;

/* Whether every name served is registered here now. */
@property (atomic, readonly) BOOL serving;

/* On the thread only: a connection to the program registered as name,
   with the timeouts set, kept until it dies; nil when there is none.
   died runs on this thread when a kept connection dies. */
- (NSConnection *)connectionTo:(NSString *)name died:(void (^)(void))died;

/* On the thread only: forgets the kept connection to name. */
- (void)dropConnectionTo:(NSString *)name;

@end
