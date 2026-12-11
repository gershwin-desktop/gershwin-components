/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPlayRules_h
#define SLPlayRules_h

#import <Foundation/Foundation.h>

@class SLTrack;

/// How a song that stopped sounding counts.
typedef NS_ENUM(NSInteger, SLPlayOutcome) {
    SLPlayOutcomeNone,      // neither: left early on, or after a while
    SLPlayOutcomePlayed,    // heard to its end, or nearly
    SLPlayOutcomeSkipped    // passed over after a moment's listening
};

/// Where a song starts, in seconds: where it was left if it remembers
/// that, else its start time.
NSTimeInterval SLStartPositionOfTrack(SLTrack *track);

/// Where it ends, in seconds: its stop time if that comes before the end
/// of the file.  duration is the file's length, 0 if not known yet.
NSTimeInterval SLEndPositionOfTrack(SLTrack *track, NSTimeInterval duration);

/// How the song counts when it stops sounding at position, having
/// started at from.  duration as for SLEndPositionOfTrack.
SLPlayOutcome SLOutcomeOfPlay(SLTrack *track, NSTimeInterval from, NSTimeInterval position,
                              NSTimeInterval duration);

/// What a song that remembers its position keeps when it stops sounding
/// at position, in milliseconds: nothing once it was heard to its end.
NSInteger SLBookmarkAfterPlay(SLTrack *track, NSTimeInterval position, SLPlayOutcome outcome);

/// What shuffling keeps together.  The raw values are kept in the
/// defaults.
typedef NS_ENUM(NSInteger, SLShuffleMode) {
    SLShuffleSongs,
    SLShuffleAlbums,
    SLShuffleGroupings
};

/// A shuffled playing order of the songs, as indexes into them: the one
/// at current first and the rest of its album (or grouping) after it,
/// then the other albums in random order, each in the order of the list,
/// and last the songs of the first album that came before current.
/// Songs without a grouping are each their own.  For SLShuffleSongs
/// every song is on its own.
NSArray *SLShuffledOrder(NSArray *tracks, NSUInteger current, SLShuffleMode mode);

/// How long sound fades with fading on, in seconds, as in Player.
extern const NSTimeInterval SLFadeLength;
/// The longest crossfade between songs, in seconds.
extern const NSTimeInterval SLLongestCrossfade;

/// How long each kind of change sounds, in seconds; 0 is at once.
typedef struct {
    /// Pause, stop, resume, switching songs by hand and streams fading in.
    NSTimeInterval fade;
    /// A song that ends into the next one; 0 plays them end to end.
    NSTimeInterval crossfade;
    /// Radio stations and podcast episodes starting, stopping, switching.
    NSTimeInterval streams;
} SLFadeLengths;

/// The lengths for the two settings: fading on or off, and the crossfade
/// between songs (0 for none; clamped to SLLongestCrossfade).
SLFadeLengths SLFadeLengthsFor(BOOL fades, NSTimeInterval crossfade);

/// The share of the volume left at fraction t (0 to 1) of a fade out:
/// smoothstep, so it starts and ends gently.
double SLFadeOutLevel(double t);

#endif /* SLPlayRules_h */
