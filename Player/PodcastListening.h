/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastListening_h
#define PodcastListening_h

#import <Foundation/Foundation.h>

@class PodcastEpisode;
@class PlayerResumeStore;

/**
 * The rules of listening to spoken episodes, shared by every program
 * that plays podcasts: where an episode goes on, when it counts as
 * heard, how far the skip buttons go, and the chapters around a time.
 * Positions and speeds are kept in Player's PlayerResumeStore.
 */

/// How far Skip Back and Skip Forward go.
extern const NSTimeInterval PodcastSkipBackSeconds;     // 15
extern const NSTimeInterval PodcastSkipForwardSeconds;  // 30

/// The key the playback memory knows an episode by: "podcast:" and its
/// identifier (its show's feed and its guid), else, for an episode whose
/// show is not known, "podcast:" and its guid or its enclosure address;
/// nil without either.
NSString *PodcastResumeKey(PodcastEpisode *episode);
/// Moves what the playback memory kept under the episode's key of before
/// episodes were known within their show (place, speed, bookmarks) to its
/// key now, unless something is kept there already.
void PodcastMigrateResumeMemory(PlayerResumeStore *store, PodcastEpisode *episode);
/// The key a show's speed is kept under.
NSString *PodcastShowSpeedKey(NSString *feedURL);

/// Where a skip of DELTA seconds from POSITION lands: never before the
/// start, and short of the end when the length is known.
NSTimeInterval PodcastSkipTarget(NSTimeInterval position, NSTimeInterval delta, NSTimeInterval duration);

/// Whether an episode stopped at POSITION was heard: within the last
/// 30 seconds or the last 2 percent of its length.
BOOL PodcastPositionCountsAsPlayed(NSTimeInterval position, NSTimeInterval duration);

/// Where an episode goes on when played again: the remembered place
/// (a little earlier after a long pause), or the start when it was
/// heard to its end or nothing is remembered.
NSTimeInterval PodcastResumePosition(PlayerResumeStore *store, NSString *key,
                                     NSTimeInterval duration, NSDate *now);

/// The chapter that plays at TIME (PodcastChapter objects in any order),
/// NSNotFound before the first or without chapters.
NSUInteger PodcastChapterIndexAtTime(NSArray *chapters, NSTimeInterval time);
/// Previous Chapter: the start of the chapter that plays, or of the one
/// before when it began less than 3 seconds ago; -1 without chapters.
NSTimeInterval PodcastPreviousChapterStart(NSArray *chapters, NSTimeInterval time);
/// Next Chapter: the start of the chapter after TIME; -1 when none.
NSTimeInterval PodcastNextChapterStart(NSArray *chapters, NSTimeInterval time);

#endif /* PodcastListening_h */
