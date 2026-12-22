/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastLibrary_h
#define PodcastLibrary_h

#import <Foundation/Foundation.h>

@class PodcastEpisode;
@class PodcastFeedFetch;
@class PodcastShowSettings;
@class PodcastSharedFile;

/// Which episodes of a show a list shows.
typedef enum {
    PodcastEpisodesAll = 0,
    PodcastEpisodesUnplayed,
    PodcastEpisodesDownloaded
} PodcastEpisodeFilter;

/// How long an episode that came out stays marked New, unless played.
extern const NSTimeInterval PodcastNewEpisodeAge;

/**
 * PodcastLibrary
 *
 * What is known of the subscribed shows between launches: every episode
 * their feeds ever listed (feeds drop old ones), when each was first
 * seen (which makes it New), the validators that make an unchanged feed
 * cheap to ask for, when each show was last checked and how that went,
 * each show's settings and when episodes were played. Kept in one
 * property list; shows are known by their feed address and episodes by
 * -[PodcastEpisode identifier].
 */
@interface PodcastLibrary : NSObject
{
@private
    NSString *_path;
    PodcastSharedFile *_file;
    NSDate *_lastLook;
    NSMutableDictionary *_shows;   // feed URL -> NSMutableDictionary
    NSMutableDictionary *_episodeCache;  // feed URL -> NSArray of PodcastEpisode
    NSMutableDictionary *_playedDates;   // episode identifier -> NSDate
    BOOL _dirty;
}

- (instancetype)initWithFile:(NSString *)path;

/// The show's episodes, newest first; nil before its feed was read.
- (NSArray *)episodesOfFeed:(NSString *)feedURL;
/// Merges a reading of the feed with what was read before and returns
/// the episodes that came out since: none on the show's first reading
/// but its newest, so that subscribing brings no flood of downloads.
- (NSArray *)noteEpisodes:(NSArray *)episodes ofFeed:(NSString *)feedURL atDate:(NSDate *)date;
/// Takes in the outcome of a check: the validators, the error if it
/// failed, the episodes if it was read. Returns the new episodes.
- (NSArray *)noteFetch:(PodcastFeedFetch *)fetch ofFeed:(NSString *)feedURL atDate:(NSDate *)date;
/// When the episode was first seen, nil if it never was.
- (NSDate *)firstSeenDateOfEpisode:(PodcastEpisode *)episode ofFeed:(NSString *)feedURL;
/// Seen first within PodcastNewEpisodeAge of NOW (the caller leaves out
/// those played).
- (BOOL)isEpisodeNew:(PodcastEpisode *)episode ofFeed:(NSString *)feedURL atDate:(NSDate *)now;

- (NSString *)etagOfFeed:(NSString *)feedURL;
- (NSString *)lastModifiedOfFeed:(NSString *)feedURL;
/// When the feed was last asked for, nil if never.
- (NSDate *)lastCheckOfFeed:(NSString *)feedURL;
/// Why the last check failed, nil if it did not.
- (NSString *)errorOfFeed:(NSString *)feedURL;

- (PodcastShowSettings *)settingsOfFeed:(NSString *)feedURL;
- (void)setSettings:(PodcastShowSettings *)settings ofFeed:(NSString *)feedURL;

/// When the episode was marked played, nil if not known.
- (NSDate *)playedDateOfEpisode:(PodcastEpisode *)episode;
- (void)setPlayedDate:(NSDate *)date ofEpisode:(PodcastEpisode *)episode;

/// Forgets everything of a show (on unsubscribing).
- (void)forgetFeed:(NSString *)feedURL;
/// The feeds known.
- (NSArray *)feeds;

/// Reads the file again if the other program wrote it since and nothing
/// waits to be saved here (else the save merges); YES if read again.
/// Done on its own, at most every second, when the library is asked.
- (BOOL)reloadIfChanged;

- (BOOL)isDirty;
/// Writes the list atomically.
- (BOOL)save;

@end

/// Episodes newest first; those without a date last, in the order given.
NSArray *PodcastEpisodesNewestFirst(NSArray *episodes);

/// The episodes the filter lets through, in the order given.
NSArray *PodcastFilterEpisodes(NSArray *episodes, PodcastEpisodeFilter filter,
                               BOOL (^played)(PodcastEpisode *episode),
                               BOOL (^downloaded)(PodcastEpisode *episode));

/// How many of the episodes have not been played.
NSUInteger PodcastUnplayedCount(NSArray *episodes, BOOL (^played)(PodcastEpisode *episode));

#endif /* PodcastLibrary_h */
