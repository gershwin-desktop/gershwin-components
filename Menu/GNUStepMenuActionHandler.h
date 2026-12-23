/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface GNUStepMenuActionHandler : NSObject
+ (void)performMenuAction:(id)sender;

// Returns a connection to an already looked-up client that the CALLING thread
// can use, WITHOUT performing a DO name lookup, or nil.
// Safe to call on the main thread even if the client is stalled.
+ (NSConnection *)existingConnectionForClient:(NSString *)clientName;

// Records the client port of a connection made by any thread (typically a
// background probe) so later main-thread lookups never block on the name
// server.
+ (void)cacheConnection:(NSConnection *)connection forClient:(NSString *)clientName;

// The root proxy of an already looked-up client for the main thread, or nil.
// Kept after the first call, so only that one waits for the client; calls
// through it wait up to `limit` seconds each.  nil at once for a client that is
// known not to answer.
+ (id)proxyForClient:(NSString *)clientName waitingAtMost:(NSTimeInterval)limit;

// A call to the client timed out: it is not waited for again until it
// sends something, which it is asked to do as soon as it runs again.  windowId
// is 0 for the application menu.
+ (void)clientDidNotAnswer:(NSString *)clientName forWindow:(unsigned long)windowId;

// The client sent something, so it answers (again).  Callable from any thread.
+ (void)clientIsAlive:(NSString *)clientName;
@end
