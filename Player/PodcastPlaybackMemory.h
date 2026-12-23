/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastPlaybackMemory_h
#define PodcastPlaybackMemory_h

#import <Foundation/Foundation.h>
#import "PlayerPlaybackMachine.h"
#import "PodcastListening.h"

@class PlayerResumeStore;
@class PodcastEpisode;

/**
 * What Player and SoundLibrary keep, alike, of the episode that plays,
 * in the playback memory they share: where it goes on when it starts,
 * its place every ten seconds and at every pause (written at once the
 * first time, then every half minute, so the other program sees it),
 * when it counts as played, and that it starts over once it ended.
 */
@interface PodcastPlaybackMemory : NSObject
{
@private
    PlayerResumeStore *_store;
    NSString *_key;
    NSTimeInterval _noted;
    NSDate *_written;
    BOOL _countedPlayed;
}

- (instancetype)initWithStore:(PlayerResumeStore *)store;

/// The episode starts: what was kept under its key of before moves to
/// its key now; returns where it goes on (0 for its start).
- (NSTimeInterval)startEpisode:(PodcastEpisode *)episode duration:(NSTimeInterval)duration atDate:(NSDate *)now;
/// Notes the place of the episode that plays; YES the first time it
/// counts as played, for the caller to mark it.
- (BOOL)noteState:(PlayerPlaybackState)state position:(NSTimeInterval)position
         duration:(NSTimeInterval)duration atDate:(NSDate *)now;
/// Heard to its end: played again it starts over.
- (void)episodeEnded;
/// Keeps the place it has when the program quits.
- (void)noteBeforeQuittingState:(PlayerPlaybackState)state position:(NSTimeInterval)position;

@end

#endif /* PodcastPlaybackMemory_h */
