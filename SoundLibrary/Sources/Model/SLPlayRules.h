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

#endif /* SLPlayRules_h */
