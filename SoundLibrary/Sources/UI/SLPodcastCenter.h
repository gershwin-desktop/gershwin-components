/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPodcastCenter_h
#define SLPodcastCenter_h

#import <Foundation/Foundation.h>

@class Podcast;
@class PodcastEpisode;
@class SLPodcastCenter;

@protocol SLPodcastCenterDelegate <NSObject>
/// Something to show changed: a download's progress, a count.
- (void)podcastCenterDidChange:(SLPodcastCenter *)center;
@optional
/// The picture of a podcast was downloaded (see -artworkFileOfShow:).
- (void)podcastCenter:(SLPodcastCenter *)center didLoadArtworkOfShow:(Podcast *)show;
@end

/**
 * Podcasts beyond what Player's podcast manager offers: episodes are
 * downloaded into the music folder (and played from there), every
 * subscription's feed is checked for new episodes, which are downloaded
 * when that is switched on, and the episodes not yet played are counted.
 */
@interface SLPodcastCenter : NSObject

- (instancetype)initWithListFile:(NSString *)path folder:(NSString *)folder;

@property (nonatomic, weak) id<SLPodcastCenterDelegate> delegate;
@property (nonatomic, readonly, getter=isUpdating) BOOL updating;

/// Whether new episodes are downloaded on their own (on unless switched off).
+ (BOOL)downloadsAutomatically;

+ (NSString *)identifierOfEpisode:(PodcastEpisode *)episode;

/// The downloaded file, nil if there is none.
- (NSString *)fileOfEpisode:(PodcastEpisode *)episode;
/// 0 to 1 while downloading, else a negative number.
- (double)progressOfEpisode:(PodcastEpisode *)episode;
- (void)downloadEpisode:(PodcastEpisode *)episode ofShow:(Podcast *)show;
- (void)cancelDownloadOfEpisode:(PodcastEpisode *)episode;
/// Removes the downloaded file; the episode can still be streamed.
- (void)deleteDownloadOfEpisode:(PodcastEpisode *)episode;

/// The episodes of the show not played yet, -1 before its feed was read.
- (NSInteger)unplayedCountOfShow:(Podcast *)show;
/// The total over all subscriptions.
- (NSUInteger)unplayedCount;

/// The show's episodes as just read: counted, and if it is subscribed
/// to, its new episodes are noted (and downloaded when that is on).
- (void)noteEpisodes:(NSArray *)episodes ofShow:(Podcast *)show;
/// Every episode of the show read so far, newest first: what its feed
/// said the last time and before (Player keeps the first reading of a
/// feed), nil before its feed was read.
- (NSArray *)episodesOfShow:(Podcast *)show;
/// Reads every subscription's feed.
- (void)updateAll;
/// Counts again after an episode was played.
- (void)playedEpisodesDidChange;

/// Where the pictures of podcasts are kept, one file per feed.
@property (nonatomic, copy) NSString *artworkFolder;
/// The podcast's picture as downloaded, nil until it is.
- (NSString *)artworkFileOfShow:(Podcast *)show;
/// Downloads the podcast's picture in the background unless it is there
/// or was tried already: the one the directory named, else the feed's.
- (void)fetchArtworkOfShow:(Podcast *)show;

@end

#endif /* SLPodcastCenter_h */
