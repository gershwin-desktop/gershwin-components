/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastManager_h
#define PodcastManager_h

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@class Podcast;
@class PodcastEpisode;
@class PodcastFeed;
@class PodcastManager;
@class PodcastSharedFile;

/// Posted by the shared manager when it read again what the other
/// program changed: subscriptions, or which episodes were played.
extern NSString *const PodcastManagerFilesDidChangeNotification;

@protocol PodcastManagerDelegate <NSObject>
@optional
/// Search results were updated (or cleared, for an empty query)
- (void)podcastManagerDidUpdateSearchResults:(PodcastManager *)manager;
/// The subscription list changed (subscribe/unsubscribe, or loaded at launch)
- (void)podcastManagerDidUpdateSubscriptions:(PodcastManager *)manager;
/// Episodes for -selectShow: arrived (or failed); episodes is nil on error
- (void)podcastManager:(PodcastManager *)manager
   didUpdateEpisodesForShow:(Podcast *)show
                   episodes:(NSArray *)episodes
                      error:(NSString *)error;
/// Status text update (e.g., "Searching...", "23 podcasts")
- (void)podcastManagerDidUpdateStatus:(PodcastManager *)manager status:(NSString *)status;
/// A show's artwork was loaded from the network; the caller's list view
/// should refresh the item at this index.
- (void)podcastManager:(PodcastManager *)manager didLoadArtworkAtIndex:(NSUInteger)index;
@end

/**
 * PodcastManager
 *
 * Central coordinator for podcast search and subscriptions. Searches via
 * PodcastSearch (iTunes Search API), reads episode lists from a show's own
 * feed via PodcastFeedParser, and keeps subscriptions and played marks in
 * the podcast folder Player and SoundLibrary share (PodcastSharedFile):
 * either program's changes reach the other within seconds.
 * Episode playback itself goes through RadioManager, which already streams
 * an arbitrary URL - podcasts are stream-only, there is no downloading.
 */
@interface PodcastManager : NSObject
{
@private
    NSArray *_searchResults;      // Podcast objects
    NSMutableArray *_subscriptions;  // Podcast objects, persisted
    Podcast *_currentShow;
    NSArray *_episodes;            // PodcastEpisode objects, for _currentShow
    NSMutableDictionary *_episodeCache;  // feedURL -> NSArray of PodcastEpisode, this session only
    NSMutableDictionary *_artworkImages; // key -> NSImage
    NSMutableSet *_downloadingArtworkKeys;
    NSOperationQueue *_artworkQueue;
    NSUInteger _episodeFetchAttempt;  // bumped by every -selectShow: and -clearSelectedShow
    NSMutableDictionary *_playedEpisodeDates;  // episode identifier -> NSDate, persisted
    NSMutableDictionary *_addedDates;          // feed URL -> NSDate subscribed
    PodcastSharedFile *_subscriptionsFile;
    PodcastSharedFile *_playedFile;
    NSTimer *_lookTimer;
}

@property (nonatomic, assign) id<PodcastManagerDelegate> delegate;
@property (nonatomic, readonly) NSArray *searchResults;
@property (nonatomic, readonly) NSArray *subscriptions;
@property (nonatomic, readonly) Podcast *currentShow;
@property (nonatomic, readonly) NSArray *episodes;

/// The manager on the shared podcast folder; it reads again what the
/// other program writes every few seconds.
+ (instancetype)sharedManager;
/// A manager on the files of DIRECTORY, which takes over subscriptions
/// and played marks kept in this program's defaults before.
- (instancetype)initWithDirectory:(NSString *)directory;
/// Reads the subscriptions and played marks again if the other program
/// changed them, telling the delegate of new subscriptions; YES if
/// anything was read again.
- (BOOL)reloadIfChanged;

/// Search podcasts by query string; an empty query clears the results.
- (void)searchPodcasts:(NSString *)query;

- (void)subscribeToPodcast:(Podcast *)podcast;
/// Subscribe to Podcast in either program: the address typed is read
/// first (a mistyped address or a web page is no podcast) and the show
/// named as its feed says; COMPLETION gets the show and the episodes
/// read, or why not, in words (at once for an address that is none).
- (void)subscribeToFeedAddress:(NSString *)typed
                    completion:(void (^)(Podcast *show, NSArray *episodes, NSString *error))completion;
/// Import Podcasts: subscribes to the shows of the OPML file not
/// subscribed to yet (ADDED) and returns what to say of it; nil for a
/// file that is no OPML.
- (NSString *)importPodcastsFromData:(NSData *)data added:(NSArray **)added;
- (void)unsubscribeFromPodcast:(Podcast *)podcast;
- (BOOL)isSubscribed:(Podcast *)podcast;
/// The subscription takes the name, author and picture of its feed as
/// just read (-[Podcast takeDetailsOfFeed:]); kept if anything changed.
- (void)takeDetailsOfFeed:(PodcastFeed *)feed forShow:(Podcast *)podcast;

/// Read (and cache) the show's episode list from its feed.
- (void)selectShow:(Podcast *)podcast;
/// Refresh: the shows' feeds are read again when next chosen.
- (void)forgetReadEpisodes;
/// Back to the Shows screen: forgets the current show and its episodes.
- (void)clearSelectedShow;

/// Return the cached artwork for a show, or nil if not yet loaded.
- (NSImage *)imageForPodcast:(Podcast *)podcast;
/// Start fetching a show's artwork from the network.
- (void)prefetchArtworkForPodcast:(Podcast *)podcast atIndex:(NSUInteger)index;

/// YES once -markEpisodePlayed: has been called for this episode (identified
/// by guid, falling back to streamURL), in this or an earlier session.
- (BOOL)isEpisodePlayed:(PodcastEpisode *)episode;
/// Records that playback of this episode has started, persisted across
/// launches - the "oldest unplayed" auto-play preference reads this.
- (void)markEpisodePlayed:(PodcastEpisode *)episode;
/// Marks the episodes played (YES) or not played yet (NO), with one
/// write of the defaults.
- (void)markEpisodes:(NSArray *)episodes played:(BOOL)played;

@end

#endif /* PodcastManager_h */
