/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <sys/types.h>

/* One window's DBusMenu registration: who exports the menu, where, and
 * what the source has read of it.  A new registration of a window is a
 * new object with a new generation, so an answer or an unregister meant
 * for an earlier one (a relaunched program on a reused window id, a late
 * reply) can never touch it (DECISIONS.md candidate 4, Q006, Q151). */
@interface MBDBusRegistration : NSObject
@property (nonatomic, readonly) unsigned long window;
/* The bus name to call: the sender of RegisterWindow (its unique name,
   Q149), or the name in the window's X property. */
@property (nonatomic, readonly, copy) NSString *service;
@property (nonatomic, readonly, copy) NSString *path;
/* The program's unique bus name; nil until known (a registration from X
   properties learns it from the first answer). */
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, readonly) NSUInteger generation;

/* The source's working state, kept here so it goes with the
   registration. */
@property (nonatomic, strong) id layout;
@property (nonatomic, assign) unsigned revision;
@property (nonatomic, assign) BOOL loading;
/* Read again once the reading in flight is done (a LayoutUpdated burst
   gives one more reading, not one per signal; Q158). */
@property (nonatomic, assign) BOOL stale;
/* Readings refused so far because the menu is not exported yet (Q155). */
@property (nonatomic, assign) NSUInteger attempts;
/* A retry of a refused reading is on its way: one at a time, however
   many things asked meanwhile. */
@property (nonatomic, assign) BOOL retryPending;
/* Until then (monotonic seconds) a refused reading is asked again every
   0.1 s, not by the backoff: the window is in front while its menu is not
   exported, so the user waits for it (Q155). */
@property (nonatomic, assign) NSTimeInterval eagerUntil;
@property (nonatomic, assign) pid_t pid;
/* The changes the program announced so far, whether read or not. */
@property (nonatomic, assign) NSUInteger changes;
/* Until then (monotonic seconds) an opening menu does not wait for the
   program: it let one opening wait in vain. */
@property (nonatomic, assign) NSTimeInterval silentUntil;
/* Activations that wait for the reading in flight. */
@property (nonatomic, strong) NSMutableArray *waiting;
@end

/* The registrations by window.  Pure: no bus, no timers. */
@interface MBDBusRegistry : NSObject

/* At most capacity windows are kept; the oldest goes first (a program
   that registers windows without end cannot grow Menu, Q161). */
- (instancetype)initWithCapacity:(NSUInteger)capacity;

/* A new registration of window, replacing the window's earlier one
   (returned in *replaced, may be NULL); nil for window 0, which no window
   is (Q150), or without a service or path. */
- (MBDBusRegistration *)registerWindow:(unsigned long)window service:(NSString *)service
                                  path:(NSString *)path owner:(NSString *)owner
                              replaced:(MBDBusRegistration **)replaced;

- (MBDBusRegistration *)registrationForWindow:(unsigned long)window;
/* Whether registration is still the one of its window. */
- (BOOL)isCurrent:(MBDBusRegistration *)registration;

/* Removes window's registration if sender made it (another program's late
   unregister of a reused window id is ignored); returns it. */
- (MBDBusRegistration *)unregisterWindow:(unsigned long)window sender:(NSString *)sender;
/* The window is gone (DestroyNotify); returns what it had. */
- (MBDBusRegistration *)forgetWindow:(unsigned long)window;
/* The program with this unique name left the bus: all of its
   registrations go (Q161); returns them. */
- (NSArray *)forgetOwner:(NSString *)owner;
/* The bus went away: every registration goes; returns them. */
- (NSArray *)forgetAll;

/* The registrations a signal of sender (a unique name) on path is
   about. */
- (NSArray *)registrationsOfSender:(NSString *)sender path:(NSString *)path;
/* Every window of one program (its unique name). */
- (NSArray *)registrationsOfClient:(NSString *)client;
/* The registrations that call name and have no menu yet: asked again when
   name gets an owner (Q155). */
- (NSArray *)registrationsWaitingForName:(NSString *)name;

@end
