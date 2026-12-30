/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "GSMediaControl.h"

@class MBDOThread;
@class MBMPRIS;

/* The player the transport commands go to: the one picked (identifier)
   while it runs, else the first playing, else the first (Q359); nil
   without players. */
NSDictionary *MBMediaCurrentPlayer(NSArray *players, NSString *picked);

/* The player list as it travels to GSMediaControl clients: property list
   text, "()" when empty, since a returned collection arrives as a proxy on
   this runtime and "[]" reads back as nothing (Q360). */
NSString *MBMediaPlayersText(NSArray *players);

/* The media hub (Module "Media"): every player of the session, the MPRIS
 * ones and the native ones over Distributed Objects, in one list (players
 * as GSMediaControl.h describes them, the native ones last, in the order
 * they announced themselves), and GSMediaControl served under its name for
 * programs, whether a status item shows (Q337).  Menu knows no player by
 * name: a native player tells it the name it serves under (-addPlayer:,
 * GSMediaPlayer2Server does), and Menu asks the ones that run to do so
 * again when it starts (GSMediaControlDidStartNotification).  The list is
 * kept on the main thread and handed to the DO thread as an immutable
 * value; it changes, and the change is posted, only when something a user
 * sees differs (Q361).  Native players are asked on the DO thread, never on
 * the main one (Q355, Q358): when one announces itself, when a program asks
 * for a refresh and when a player pushes a change to the subscription it
 * gets by name (Q357); one is gone when its connection dies or a call
 * fails, so nothing polls (Q356). */
@interface MBMediaHub : NSObject <GSMediaControl>

/* mpris may be nil (no session bus). */
- (instancetype)initWithMPRIS:(MBMPRIS *)mpris thread:(MBDOThread *)thread;

/* The main run loop modes the hub's main-thread work runs in (default:
   the default mode); set before start. */
@property (nonatomic, copy) NSArray *runLoopModes;

/* Reads the players and serves GSMediaControl under serviceName on the DO
   thread; the native player is told to push its changes to that name. */
- (void)startServing:(NSString *)serviceName;

/* The players and the current one, readable from any thread. */
@property (atomic, readonly, copy) NSArray *playerList;
@property (atomic, readonly, copy) NSDictionary *current;

/* Sends a transport command (Play, Pause, PlayPause, Stop, Next,
   Previous) to the current player; NO when there is none. */
- (BOOL)send:(NSString *)command;

/* For the media status item (Media.bundle), on the main thread: the players
   as MediaPlayerEntry objects, and picking one, which takes effect at
   once. */
- (NSArray *)knownPlayers;
- (id)currentPlayer;
- (BOOL)usePlayerWithIdentifier:(NSString *)identifier;

@end

/* The names the media status item (Media.bundle) finds in the program
   that loads it, by name at run time, since the bundle links nothing of
   Menu's. */
extern NSString *const MediaHubChangedNotification;

@interface MediaPlayerEntry : NSObject
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *identity;
@property (nonatomic, readonly, copy) NSString *playbackStatus;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *artist;
@property (nonatomic, readonly) BOOL native;
@end

@interface MediaHub : MBMediaHub
/* The hub started last. */
+ (MBMediaHub *)sharedHub;
@end
