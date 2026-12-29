/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBDBus;

/* Whether a bus name is a media player's: org.mpris.MediaPlayer2.<name>;
   the bare prefix is the root object, no player (Q346). */
BOOL MBMPRISIsPlayerName(NSString *name);

/* The transport methods: Play, Pause, PlayPause, Stop, Next, Previous. */
NSArray *MBMPRISCommands(void);

/* One player as GSMediaControl lists it (identifier, identity,
   playbackStatus, title, artist, native = NO) from what its two
   interfaces answer to GetAll.  Values of an odd type count as missing;
   a player without an identity is named after its bus name, one without a
   known status is Stopped, the artists are joined with ", " (Q353). */
NSDictionary *MBMPRISPlayer(NSString *busName, NSDictionary *root, NSDictionary *player);

/* The media players on the session bus (MPRIS, Module "Media"), on the
 * main run loop through MBDBus: no thread, no wake pipe and no poll
 * (Q344, Q349, Q351).  The bus is read in full at start, and again (one
 * read at a time, a request during a read makes one more) when a signal
 * comes from a sender no read has seen (Q347, Q352); NameOwnerChanged and
 * PropertiesChanged keep it current in between.  Every call has MBDBus's
 * 2 s bound and never blocks; the transport commands wait for no answer. */
@interface MBMPRIS : NSObject

- (instancetype)initWithBus:(MBDBus *)bus;

/* The players, sorted by bus name (MBMPRISPlayer dictionaries). */
@property (nonatomic, readonly, copy) NSArray *players;

/* Runs on the main thread when players changed. */
@property (nonatomic, copy) void (^changed)(void);

/* Adds the signal rules and reads the bus. */
- (void)start;

/* Reads the bus over again. */
- (void)refresh;

/* Sends one of the transport methods (MBMPRISCommands) to a known player; NO for any other method or name, so
   a caller can reach nothing else on the bus (Q345). */
- (BOOL)send:(NSString *)method to:(NSString *)busName;

@end
