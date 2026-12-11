/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPodcastDownloads_h
#define SLPodcastDownloads_h

#import <Foundation/Foundation.h>

/**
 * What is known of podcasts beyond their feeds: which episodes were
 * downloaded and where to, and which episodes of each feed have been
 * seen, so that new ones can be told apart and fetched automatically.
 * Kept in a property list next to the library; episodes are known by
 * their guid, or their address where they have none.
 */
@interface SLPodcastDownloads : NSObject

- (instancetype)initWithFile:(NSString *)path folder:(NSString *)folder;

/// Where downloaded episodes go, a folder per podcast.
@property (nonatomic, readonly) NSString *folder;

/// The downloaded file of an episode, nil if there is none (any more).
- (NSString *)fileOfEpisode:(NSString *)episodeID;
- (void)setFile:(NSString *)path ofEpisode:(NSString *)episodeID;
/// Forgets the download (the file is the caller's to remove).
- (void)forgetEpisode:(NSString *)episodeID;
/// Every downloaded file, episode ID -> path.
- (NSDictionary *)files;

/// Notes the feed's episodes (newest first) as seen and returns those to
/// fetch automatically: the newest when the feed is new, else every
/// episode not seen before, at most limit of them.
- (NSArray *)noteEpisodes:(NSArray *)episodeIDs ofFeed:(NSString *)feedURL limit:(NSUInteger)limit;

/// Where an episode's file goes: the podcast's folder, the episode's
/// title, and the extension of its address (else of its type).
- (NSString *)pathForEpisodeTitled:(NSString *)title show:(NSString *)show
                               URL:(NSString *)url mimeType:(NSString *)mimeType;

/// Writes the list atomically.
- (BOOL)save;

@end

/// The title of a podcast feed (its channel's, not an episode's), nil
/// if the data holds none.
NSString *SLFeedTitle(NSData *feed);

/// The address of a podcast feed's own picture (the channel's
/// itunes:image, else its image url), nil if the data holds none.
NSString *SLFeedImageURL(NSData *feed);

/// The name the picture of the podcast with the feed at FEEDURL is
/// cached under: the same for the same feed, plain ASCII.
NSString *SLPodcastArtworkFileName(NSString *feedURL);

/// How many of the episodes have not been played.
NSUInteger SLUnplayedCount(NSArray *episodeIDs, BOOL (^played)(NSString *episodeID));

#endif /* SLPodcastDownloads_h */
