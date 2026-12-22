/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLPodcastDownloads_h
#define SLPodcastDownloads_h

#import <Foundation/Foundation.h>

/**
 * Which podcast episodes were downloaded and where to, kept in a
 * property list next to the library; episodes are known by their guid,
 * or their address where they have none. What else is known of the
 * shows is in Player's shared PodcastLibrary.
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
/// The bytes the downloaded files of these episodes take.
- (long long)sizeOfEpisodes:(NSArray *)episodeIDs;
/// The bytes all downloads take.
- (long long)totalSize;
/// Deletes the downloaded files of these episodes but KEEPID's and
/// forgets them; returns how many were removed.
- (NSUInteger)removeEpisodes:(NSArray *)episodeIDs except:(NSString *)keepID;

/// Where an episode's file goes: the podcast's folder, the episode's
/// title, and the extension of its address (else of its type).
- (NSString *)pathForEpisodeTitled:(NSString *)title show:(NSString *)show
                               URL:(NSString *)url mimeType:(NSString *)mimeType;

/// Writes the list atomically.
- (BOOL)save;

@end

/// The name the picture of the podcast with the feed at FEEDURL is
/// cached under: the same for the same feed, plain ASCII.
NSString *SLPodcastArtworkFileName(NSString *feedURL);

#endif /* SLPodcastDownloads_h */
