/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GSMediaPlayer2_h
#define GSMediaPlayer2_h

#import <Foundation/Foundation.h>

/**
 * The media player remote interface of Gershwin: how a program starts,
 * stops and pauses a media player running in the same session.
 *
 * This is the Distributed Objects counterpart of the XDG MPRIS interface
 * (org.mpris.MediaPlayer2.Player).  Gershwin components talk over an
 * NSConnection instead of D-Bus, so it keeps the shape of MPRIS - the
 * same method names, the same playback states, one registered name per
 * player - and adds the pause ownership below, which MPRIS has no need
 * for because it has no client that must silence the player for a while.
 *
 * MediaRemote/PROTOCOL.md describes the whole interface, including what
 * a client owes the player after it asked for silence.
 */

/// What -playbackStatus answers: the playback states of MPRIS, spelled
/// the same way.
///
/// These are the words MPRIS itself uses on the bus, and they are defined
/// here rather than in the .m so that a program which only needs to say
/// which state something is in - Menu, which steers players on the bus -
/// can use them without linking the client below.  A state read over D-Bus
/// compares equal to one of these.
#define GSMediaPlayer2Playing @"Playing"
#define GSMediaPlayer2Paused  @"Paused"
#define GSMediaPlayer2Stopped @"Stopped"

/// What the name a player registers its interface under begins with.  Each
/// player has a name of its own (GSMediaPlayer2Server picks it), as MPRIS
/// players register org.mpris.MediaPlayer2.<name>, so any number of them
/// can run, and each tells Menu its name (GSMediaControl's -addPlayer:).
/// Nobody looks a player up by a name known in advance.
#define GSMediaPlayer2ServicePrefix @"io.github.gershwin-desktop.MediaPlayer2."

/**
 * The remote interface itself.  The server class declares conformance
 * and the client sets it on its proxy with -setProtocolForProxy:, so
 * both sides agree on the qualifiers (bycopy) below.
 */
@protocol GSMediaPlayer2 <NSObject>

/* Transport control (MPRIS: Play, Pause, PlayPause, Stop, Next,
   Previous).  Each one does nothing when it makes no sense for what is
   loaded; they never raise. */

/// Plays the loaded item, or the loaded one again after Stop.
- (void)play;
/// Pauses what plays.  A live radio stream cannot be paused and is
/// stopped instead, which leaves the player silent all the same.
- (void)pause;
/// Plays when stopped or paused, pauses when it plays: the button.
- (void)playPause;
/// Stops playback; what is loaded stays loaded.
- (void)stop;
/// The item after the current one.
- (void)next;
/// The item before the current one.
- (void)previous;

/* State (MPRIS: PlaybackStatus, Identity). */

/// GSMediaPlayer2Playing, GSMediaPlayer2Paused or GSMediaPlayer2Stopped.
- (bycopy NSString *)playbackStatus;
/// The name of the player, e.g. "Player".
- (bycopy NSString *)identity;

/* Pausing for one client.  This is what MPRIS does not have, and the
   reason this interface exists: a program that must silence the player
   - Whisper while its microphone is open - pauses it and gives the pause
   back afterwards, without being able to take a player the user paused
   for themselves along with it.

   `client` is a token that stands for the asking process, see
   +[GSMediaPlayer2Client clientToken].

   The player keeps at most one pause at a time.  It is dropped when the
   player plays or stops for a reason of its own (the user pressing a
   button, a stream failing), and then -resumeForClient: has nothing to
   give back. */

/// Asks the player to fall silent for `client`.
/// Returns YES only when the player was playing and is now paused
/// because of this call - the client then owns the pause and owes the
/// player a -resumeForClient:.  A second -pauseForClient: from the same
/// client answers YES again and changes nothing.  It answers NO when
/// nothing plays (there is nothing to silence), when the player is
/// already paused for someone else or for the user (not ours to
/// resume), or when another client holds the pause.
- (BOOL)pauseForClient:(bycopy NSString *)client;
/// Gives back a pause taken with -pauseForClient: by the same `client`.
/// The player plays again if it can.  Returns YES when this client held
/// the pause and released it, NO when it held nothing - the caller then
/// must not assume the player is playing.
- (BOOL)resumeForClient:(bycopy NSString *)client;

@optional

/* Saying that something changed.
 *
 * Everything above is a question, and a question is answered with the state
 * as it was when the player last looked.  That is enough for a client that
 * only presses buttons - it presses one and the player does what it was
 * asked - but not for a client that *shows* the state, such as Menu's media
 * extra.  Shown state has to be current, and a client cannot get that by
 * asking, because asking is what it is trying to avoid doing sixty times a
 * minute to no purpose.  MPRIS solves this with a PropertiesChanged signal;
 * there is no such thing here, so the player is asked to push instead.
 *
 * A client subscribes by giving the player the name it is registered under,
 * and the player calls -stateDidChange on that name whenever its state
 * moves.  The call is oneway: the player is in the middle of playing a track
 * or answering somebody else, and must not wait for a listener to be ready.
 *
 * A name and not a connection because this runtime cannot send one: an
 * NSConnection is not encodable across Distributed Objects at all
 * (-[NSConnection encodeWithCoder:] raises by design), so a client that
 * handed over its connection would get an exception instead of a
 * subscription.  A registered name is what every other part of Gershwin uses
 * to be found, and it encodes as the string it is.
 *
 * Both methods are optional.  A client asks for the subscription with
 * -respondsToSelector: first, because an older player does not have them
 * and a client that assumes they exist gets an exception instead of a
 * slower but working display.  The two are optional together: a player that
 * has -subscribeWatcher: has -stateDidChange.
 */

/* Subscribes the service registered under `serviceName`: it is sent
 * -stateDidChange whenever the player starts, stops, pauses or resumes.
 * Answers NO when the player will not take a subscription, and the client
 * then falls back to asking on a timer. */
- (BOOL)subscribeWatcher:(bycopy NSString *)serviceName;

/// Sent to a subscriber when the player starts, stops, pauses or resumes.
/// The subscriber's job is to ask -playbackStatus again: this says that
/// something moved, not what it moved to, so a player that is mid-change
/// does not have to describe a state it has not settled into.
///
/// A subscriber that has gone away is dropped silently: watching a player is
/// not worth an error, and the player must not be held up by a listener that
/// is no longer listening.
- (oneway void)stateDidChange;

@end

/**
 * The server side, for any program that plays media: serves a
 * GSMediaPlayer2 object under a name of its own and tells Menu about it, so
 * the menu bar steers it, and tells Menu again whenever Menu starts.  A
 * program needs nothing else:
 *
 *     server = [[GSMediaPlayer2Server alloc] initWithPlayer:remote];
 *     [server start];
 *
 * Requests arrive on the run loop that called -start, also while a panel
 * or a menu is open there.
 */
@interface GSMediaPlayer2Server : NSObject
{
    id<GSMediaPlayer2> player;  // not retained: the program owns it
    NSConnection *connection;   // retained while serving
    NSString *serviceName;      // retained
    NSString *controlName;      // retained, nil for Menu's
}

/// The name this process serves under: the prefix, the program's name and
/// its process id, so two players, or two copies of one, never collide.
+ (NSString *)serviceNameForThisProcess;

- (id)initWithPlayer:(id<GSMediaPlayer2>)aPlayer;
/// Registers the player and tells Menu.  NO when the name could not be
/// registered (no name server).
- (BOOL)start;
/// Stops serving and forgets Menu; Menu drops the player as its
/// connection goes.
- (void)stop;
/// The name it serves under, nil before -start.
- (NSString *)serviceName;
/// Tells Menu about the player now (done by -start and whenever Menu
/// starts).
- (void)announce;
/// The name of the media control service it tells, nil (the default) for
/// Menu's, GSMediaControlServiceName; the tests use one of their own.
- (void)setControlServiceName:(NSString *)name;

@end

/**
 * The client side: finds the players Menu knows over Distributed Objects
 * and pairs -pauseForClient: with -resumeForClient: for this process.
 */
@interface GSMediaPlayer2Client : NSObject
{
}

/// The token this process claims pauses with: its name and process id,
/// so two clients never share a pause.
+ (NSString *)clientToken;

/// A proxy for the player registered under `name`, or nil when no such
/// player runs.  The proxy carries this protocol and short timeouts.
+ (id<GSMediaPlayer2>)proxyForService:(NSString *)name;

/// The names of the native players Menu knows, in its order; empty when
/// Menu does not run.
+ (NSArray *)playerServiceNames;

/// Asks every native player that plays to fall silent for this process.
/// YES means at least one is silent because of this call, which obliges
/// the caller to send +resumePlayer as soon as it needs the sound back -
/// including when it quits.  NO means there was nothing to give back
/// later.
+ (BOOL)pausePlayer;

/// Gives back the pauses +pausePlayer took.  YES when at least one was
/// held by this process and released.
+ (BOOL)resumePlayer;

@end

#endif /* GSMediaPlayer2_h */
