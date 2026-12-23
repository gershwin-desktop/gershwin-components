/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastFeedParser_h
#define PodcastFeedParser_h

#import <Foundation/Foundation.h>

/**
 * PodcastFeed
 *
 * What one reading of a feed found: the show's own details (its
 * channel's, not an episode's) and its episodes in feed order.
 */
@interface PodcastFeed : NSObject
{
@private
    NSString *_title;
    NSString *_author;
    NSString *_imageURL;
    NSString *_summary;
    NSString *_link;
    NSArray *_episodes;
}
@property (nonatomic, retain) NSString *title;
/// <itunes:author>, else <author>
@property (nonatomic, retain) NSString *author;
/// The channel's <itunes:image href>, else its <image><url>
@property (nonatomic, retain) NSString *imageURL;
@property (nonatomic, retain) NSString *summary;
@property (nonatomic, retain) NSString *link;
/// PodcastEpisode objects, those with something to play
@property (nonatomic, retain) NSArray *episodes;
@end

typedef enum {
    PodcastFetchFailed = 0,
    /// The server said the feed did not change since the last reading
    PodcastFetchUnchanged,
    PodcastFetchRead
} PodcastFetchOutcome;

/**
 * PodcastFeedFetch
 *
 * The outcome of asking for a feed with the validators of the last
 * reading, so that an unchanged feed costs one short answer.
 */
@interface PodcastFeedFetch : NSObject
{
@private
    PodcastFetchOutcome _outcome;
    PodcastFeed *_feed;
    NSString *_etag;
    NSString *_lastModified;
    NSString *_errorText;
}
@property (nonatomic, assign) PodcastFetchOutcome outcome;
/// The feed read, nil unless the outcome is PodcastFetchRead
@property (nonatomic, retain) PodcastFeed *feed;
/// The validators to send next time (ETag, Last-Modified), nil if none
@property (nonatomic, retain) NSString *etag;
@property (nonatomic, retain) NSString *lastModified;
/// Why it failed, for the user
@property (nonatomic, retain) NSString *errorText;
@end

/**
 * PodcastFeedParser
 *
 * Downloads a podcast's RSS feed and parses its <item> entries into
 * PodcastEpisode objects. Does not download episode audio.
 */
@interface PodcastFeedParser : NSObject <NSXMLParserDelegate>

/// Download and parse feedURL; completion runs on the main thread.
+ (void)fetchEpisodesForFeedURL:(NSString *)feedURL
                      completion:(void(^)(NSArray *episodes, NSError *error))completion;

/// The feed in DATA, nil if it is not a podcast feed (an RSS document).
+ (PodcastFeed *)feedWithData:(NSData *)data;
/// The same, with the addresses in it that are relative to where it was
/// found (BASE, after redirects) made whole.
+ (PodcastFeed *)feedWithData:(NSData *)data baseURL:(NSURL *)base;

/// The request for a feed, conditional when the last reading left
/// validators (If-None-Match, If-Modified-Since).
+ (NSURLRequest *)requestForFeedURL:(NSString *)feedURL etag:(NSString *)etag
                       lastModified:(NSString *)lastModified;
/// What the answer to such a request means.
+ (PodcastFeedFetch *)fetchResultWithData:(NSData *)data response:(NSURLResponse *)response
                                    error:(NSError *)error;
/// Asks for the feed with the validators given; completion runs on the
/// main thread.
+ (void)fetchFeedURL:(NSString *)feedURL etag:(NSString *)etag lastModified:(NSString *)lastModified
          completion:(void(^)(PodcastFeedFetch *result))completion;

@end

/// The feed address a person typed or pasted, made one to ask: the
/// feed:, itpc: and pcast: schemes become http, an address without a
/// scheme gets https. nil if it cannot be a feed's address.
NSString *PodcastFeedAddress(NSString *typed);

#endif /* PodcastFeedParser_h */
