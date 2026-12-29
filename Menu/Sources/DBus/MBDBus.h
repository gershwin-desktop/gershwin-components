/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The D-Bus module (ARCHITECTURE.md sections 2 and 7): a small typed
 * wrapper on libdbus for one private connection to the session bus.  It
 * runs on the main run loop through libdbus's watch, timeout and
 * dispatch-status callbacks, so an idle Menu sleeps and a readable socket
 * always means work (Q135, Q172, Q349); there is no thread and no polling
 * timer.  Calls never block: each has a 2 s bound and a reply block, so
 * calls of other programs are served while a reply is outstanding (Q139,
 * Q141, Q148).  Values cross as Foundation values: integers and booleans
 * as NSNumber, strings and object paths as NSString, byte arrays as
 * NSData, dictionaries as NSDictionary, other arrays and structs as
 * NSArray, variants unwrapped; a value of a type the reader does not know
 * is left out (Q165, Q353). */

/* How long a call waits for its reply, in milliseconds. */
extern const int MBDBusCallTimeout;

/* A method call to an exported object, a signal, or a call's reply. */
@interface MBDBusMessage : NSObject
@property (nonatomic, readonly, copy) NSString *sender;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly, copy) NSString *interface;
@property (nonatomic, readonly, copy) NSString *member;
/* The arguments, decoded. */
@property (nonatomic, readonly, copy) NSArray *arguments;
/* An error reply: its name ("org.freedesktop.DBus.Error.UnknownObject"). */
@property (nonatomic, readonly, copy) NSString *errorName;
/* Answers a method call (no-op for anything else or a call that wants no
   reply); signature: the D-Bus signature of arguments. */
- (void)reply:(NSString *)signature arguments:(NSArray *)arguments;
- (void)replyError:(NSString *)name text:(NSString *)text;
@end

/* A value that travels in a variant with a type its receiver demands,
   where the type of the Foundation value would not tell. */
@interface MBDBusVariant : NSObject
+ (instancetype)variantWithValue:(id)value signature:(NSString *)signature;
@property (nonatomic, readonly, strong) id value;
@property (nonatomic, readonly, copy) NSString *signature;
@end

/* reply is nil and errorName says why when the call failed (an error
   reply, no reply within the bound, the connection gone). */
typedef void (^MBDBusReply)(MBDBusMessage *reply, NSString *errorName);

/* The error of a call the program did not answer within the bound. */
extern NSString *const MBDBusNoReply;

/* How long an opening menu waits for each answer of its program, for the
   change an answer may announce (Firefox answers at once and fills the
   menu when it draws its next frame), and how long a program that let it
   wait in vain is not waited for again. */
extern const NSTimeInterval MBDBusOpeningReplyWait;
extern const NSTimeInterval MBDBusOpeningChangeWait;
extern const NSTimeInterval MBDBusSilenceLimit;

/* Seconds that only go forward, for these. */
NSTimeInterval MBDBusNow(void);

@interface MBDBus : NSObject

/* A new private connection to the session bus, or nil when there is none:
   no session bus is not fatal (Q146).  Call -start before using it. */
+ (instancetype)sessionBus;

@property (nonatomic, readonly, copy) NSString *uniqueName;
/* The main run loop modes the connection is served in (default: the
   default mode); set before -start. */
@property (nonatomic, copy) NSArray *runLoopModes;
/* Runs once when the bus connection is lost. */
@property (nonatomic, copy) void (^disconnected)(void);

/* Hooks the connection into the current (main) run loop. */
- (void)start;
/* Leaves the run loop and closes the connection. */
- (void)close;

/* Calls method; arguments are encoded after signature (nil or "" for
   none) and a value of the wrong type fails the call at once.  reply (may
   be nil) runs on the main run loop, never inside this call. */
- (void)call:(NSString *)service path:(NSString *)path interface:(NSString *)interface
      method:(NSString *)method signature:(NSString *)signature arguments:(NSArray *)arguments
       reply:(MBDBusReply)reply;

/* Serves the connection right here until done says YES or seconds are up;
   returns whether done was reached.  For the one moment that cannot come
   back later: a menu is about to open and its program has yet to fill it
   (Q168).  Inside a handler of this connection it only asks done. */
- (BOOL)serveUntil:(BOOL (^)(void))done within:(NSTimeInterval)seconds;

/* Asks the bus for a name (flags as RequestName takes them); result is
   RequestName's answer, 0 when the bus did not give one. */
- (void)requestName:(NSString *)name flags:(unsigned)flags reply:(void (^)(unsigned result))reply;

/* Delivers the signals that match rule (keys "sender", "path",
   "interface", "member", "arg0"; a missing key matches everything) to
   handler; the bus is told the rule without waiting for its answer.
   Returns a token for -removeMatch:. */
- (id)addMatch:(NSDictionary *)rule handler:(void (^)(MBDBusMessage *signal))handler;
- (void)removeMatch:(id)token;

/* Serves the method calls to path: handler answers YES when it handled
   (and replied to) the call; on NO the caller gets UnknownMethod at once
   instead of waiting for its timeout (Q140, Q144). */
- (BOOL)exportPath:(NSString *)path handler:(BOOL (^)(MBDBusMessage *call))handler;

/* Sends a signal from path (a service Menu provides, such as the status
   notifier watcher); arguments are encoded as for -call:. */
- (void)emitSignal:(NSString *)path interface:(NSString *)interface member:(NSString *)member
         signature:(NSString *)signature arguments:(NSArray *)arguments;

@end
