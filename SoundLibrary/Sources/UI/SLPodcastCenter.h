/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPodcastCenter_h
#define SLPodcastCenter_h

#import <Foundation/Foundation.h>
#import "PodcastShowSettings.h"

@class Podcast;
@class PodcastEpisode;
@class PodcastLibrary;
@class SLPodcastCenter;

@protocol SLPodcastCenterDelegate <NSObject>
/// Something to show changed: a download's progress, a count, a check.
- (void)podcastCenterDidChange:(SLPodcastCenter *)center;
@optional
/// The picture of a podcast was downloaded (see -artworkFileOfShow:).
- (void)podcastCenter:(SLPodcastCenter *)center didLoadArtworkOfShow:(Podcast *)show;
@end

/**
 * Podcasts beyond what Player's podcast manager offers, on Player's
 * shared podcast library (PodcastLibrary, PodcastShowSettings):
 * episodes are downloaded into the music folder (and played from
 * there), subscriptions are checked for new episodes on a schedule,
 * which are downloaded and kept as each show's settings say, and the
 * episodes not yet played are counted.
 */
@interface SLPodcastCenter : NSObject

- (instancetype)initWithListFile:(NSString *)path libraryFile:(NSString *)libraryPath
                          folder:(NSString *)folder;

@property (nonatomic, weak) id<SLPodcastCenterDelegate> delegate;
@property (nonatomic, readonly) PodcastLibrary *library;
/// Some show is being checked.
@property (nonatomic, readonly, getter=isUpdating) BOOL updating;
/// The episode that plays: its download is never removed meanwhile.
@property (nonatomic, copy) NSString *playingEpisodeID;

/// Whether new episodes are downloaded on their own (on unless switched
/// off), for shows that follow the preference.
+ (BOOL)downloadsAutomatically;
/// How often subscriptions are checked (every hour unless set).
+ (PodcastRefreshInterval)refreshInterval;
+ (void)setRefreshInterval:(PodcastRefreshInterval)interval;

+ (NSString *)identifierOfEpisode:(PodcastEpisode *)episode;

/// The downloaded file, nil if there is none.
- (NSString *)fileOfEpisode:(PodcastEpisode *)episode;
/// 0 to 1 while downloading, else a negative number.
- (double)progressOfEpisode:(PodcastEpisode *)episode;
- (void)downloadEpisode:(PodcastEpisode *)episode ofShow:(Podcast *)show;
- (void)cancelDownloadOfEpisode:(PodcastEpisode *)episode;
/// Removes the downloaded file; the episode can still be streamed.
- (void)deleteDownloadOfEpisode:(PodcastEpisode *)episode;
/// Removes every download of the show but the episode that plays.
- (void)removeDownloadsOfShow:(Podcast *)show;
/// Forgets the show, deleting its downloads first when asked to.
- (void)forgetShow:(Podcast *)show removingDownloads:(BOOL)removeDownloads;
/// The bytes the downloads of a show take, and of all subscribed shows.
- (long long)downloadSizeOfShow:(Podcast *)show;
- (long long)downloadSize;

/// Checks the show's feed now (Refresh).
- (void)refreshShow:(Podcast *)show;
/// Checks every subscription now (Refresh All).
- (void)refreshAll;
/// Checks the subscriptions the schedule says are due.
- (void)refreshDue;
/// Checks every subscription that is checked on its own: on launch.
- (void)refreshAtLaunch;
- (BOOL)isRefreshingShow:(Podcast *)show;
/// Why the show's last check failed, nil if it did not.
- (NSString *)errorOfShow:(Podcast *)show;

- (BOOL)isEpisodePlayed:(PodcastEpisode *)episode;
/// Came out lately and not played yet.
- (BOOL)isEpisodeNew:(PodcastEpisode *)episode ofShow:(Podcast *)show;
- (void)markEpisodes:(NSArray *)episodes played:(BOOL)played;

/// The episodes of the show not played yet, -1 before its feed was read.
- (NSInteger)unplayedCountOfShow:(Podcast *)show;
/// The total over all subscriptions.
- (NSUInteger)unplayedCount;

/// The show's episodes as just read: kept, and if it is subscribed to,
/// its new episodes are noted (and downloaded as its settings say).
- (void)noteEpisodes:(NSArray *)episodes ofShow:(Podcast *)show;
/// Every episode of the show read so far, newest first: what its feed
/// said the last time and before, nil before its feed was read.
- (NSArray *)episodesOfShow:(Podcast *)show;
/// Counts again after an episode was played.
- (void)playedEpisodesDidChange;

- (PodcastShowSettings *)settingsOfShow:(Podcast *)show;
/// Takes the settings and applies what they keep at once.
- (void)setSettings:(PodcastShowSettings *)settings ofShow:(Podcast *)show;
/// A subscription ended: what is known of the show goes (its downloads
/// stay in the music folder).
- (void)forgetShow:(Podcast *)show;

/// Where the pictures of podcasts are kept, one file per feed.
@property (nonatomic, copy) NSString *artworkFolder;
/// The podcast's picture as downloaded, nil until it is.
- (NSString *)artworkFileOfShow:(Podcast *)show;
/// Downloads the podcast's picture in the background unless it is there
/// or was tried already: the one the directory named, else the feed's.
- (void)fetchArtworkOfShow:(Podcast *)show;

@end

#endif /* SLPodcastCenter_h */
