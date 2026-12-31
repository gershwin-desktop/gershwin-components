/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Status items of other programs (PLAN "Status items" part 4): a program
 * that makes items on [NSStatusBar systemStatusBar] sends their state to
 * Menu over Distributed Objects, and Menu shows them as items of its own
 * bar.  Everything travels as oneway messages, so a hung program never
 * stops Menu and Menu never stops a program.  The program is the client
 * (SBRemoteClient, started by StatusItems.bundle); Menu's status items
 * host serves (SBRemoteHost). */

#ifndef STATUSBAR_SBREMOTE_H
#define STATUSBAR_SBREMOTE_H

#import <AppKit/AppKit.h>
#import "SBRemoteProtocols.h"

/* The name Menu serves under: scoped to the user and the display. */
NSString *SBRemoteServerName(void);

/* The serving side, in Menu. */
@interface SBRemoteHost : NSObject <SBRemoteHostProtocol>
- (instancetype)initWithName:(NSString *)name;
/* Registers the name on the calling thread's run loop; returns whether it
   is registered.  Announces itself when announces is YES (the default). */
- (BOOL)start;
- (void)stop;
@property (nonatomic) BOOL announces;
/* The bar the items are shown on (the session's bar; a test's own). */
@property (nonatomic, strong) NSStatusBar *bar;
@property (nonatomic, readonly) NSUInteger clientCount;
@end

/* Whether this program serves (it is Menu): its own items need no
   sending. */
BOOL SBRemoteHostIsServing(void);

/* The program's side. */
@interface SBRemoteClient : NSObject <SBRemoteClient>
- (instancetype)initWithServerName:(NSString *)name bundleIdentifier:(NSString *)identifier;
/* The bar whose items are sent (set before -start; the session's bar). */
@property (nonatomic, strong) NSStatusBar *bar;
/* Follows the bar; connects when the first item is there. */
- (void)start;
/* Leaves Menu: its items go with the connection.  A later change
   connects again. */
- (void)stop;
/* Sends the state now instead of at the end of the run loop pass. */
- (void)flush;
@property (nonatomic, readonly) BOOL connected;
@end

/* The client of this program, made once; what StatusItems.bundle calls. */
void SBRemoteClientStartForProgram(void);

#endif
