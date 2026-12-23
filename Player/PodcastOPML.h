/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastOPML_h
#define PodcastOPML_h

#import <Foundation/Foundation.h>

/**
 * PodcastOPML
 *
 * Subscriptions in and out of OPML files, the form podcast programs
 * exchange them in.
 */
@interface PodcastOPML : NSObject

/// The shows of an OPML file (Podcast objects with name and feed
/// address), each once, nested outlines included; nil if the data is
/// not OPML.
+ (NSArray *)podcastsInData:(NSData *)data;

/// An OPML file of the shows.
+ (NSData *)dataWithPodcasts:(NSArray *)podcasts title:(NSString *)title;

@end

#endif /* PodcastOPML_h */
