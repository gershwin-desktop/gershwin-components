/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastEpisode_h
#define PodcastEpisode_h

#import <Foundation/Foundation.h>

/**
 * PodcastEpisode
 *
 * One entry (<item>) of a podcast's RSS feed. Player re-reads the feed
 * each time a show's episode list is opened; -propertyList lets a
 * library keep what it read (PodcastLibrary).
 */
@interface PodcastEpisode : NSObject
{
@private
    NSString *_title;
    NSString *_pubDateString;
    NSDate *_pubDate;
    NSString *_durationString;
    NSString *_summary;
    NSString *_streamURL;
    NSString *_mimeType;
    NSString *_guid;
    NSArray *_chapters;
    NSString *_chaptersURL;
    long long _enclosureLength;
    NSString *_link;
    NSString *_notesHTML;
    NSString *_feedURL;
    NSString *_localID;
}

@property (nonatomic, retain) NSString *title;
/// The <pubDate> text as the feed wrote it, kept for display even when it
/// could not be parsed into -pubDate.
@property (nonatomic, retain) NSString *pubDateString;
/// Best-effort parse of pubDateString; nil if the feed used a format we
/// don't recognize.
@property (nonatomic, retain) NSDate *pubDate;
/// <itunes:duration> as the feed wrote it (seconds, or H:MM:SS, or MM:SS)
@property (nonatomic, retain) NSString *durationString;
@property (nonatomic, retain) NSString *summary;
/// <enclosure url="...">, the audio stream to play
@property (nonatomic, retain) NSString *streamURL;
/// <enclosure type="...">, e.g. "audio/mpeg"
@property (nonatomic, retain) NSString *mimeType;
@property (nonatomic, retain) NSString *guid;
/// Chapters read inline from the feed (Podlove Simple Chapters), in feed
/// order; nil if the feed had none. PodcastChapter objects.
@property (nonatomic, retain) NSArray *chapters;
/// Podcast Namespace <podcast:chapters url>: a JSON file of chapters to
/// fetch lazily, only used when -chapters is nil.
@property (nonatomic, retain) NSString *chaptersURL;

/// <enclosure length="...">, the file's size in bytes; 0 when the feed
/// did not say (many feeds write 0).
@property (nonatomic, assign) long long enclosureLength;
/// The episode's own web page (<link>), nil if the feed has none.
@property (nonatomic, retain) NSString *link;
/// The richest show notes the feed has: <content:encoded>, else
/// <description>, else <itunes:summary>; HTML as the feed wrote it.
@property (nonatomic, retain) NSString *notesHTML;

/// The feed of the show the episode belongs to, set by whoever read or
/// kept it; nil when not known.
@property (nonatomic, retain) NSString *feedURL;
/// What the episode is known by within its feed, when the guid (else
/// the address) is not enough: the feed lists another item under it
/// too. Set by the feed reader; nil otherwise.
@property (nonatomic, retain) NSString *localID;

/// What the episode is known by across readings of its feed, in the
/// played marks, downloads and playback memory: its feed's address and
/// its guid (else its address), so that two shows that both number their
/// episodes "1" are not taken for one. Never its title, which feeds edit.
- (NSString *)identifier;
/// What it was known by before episodes were known within their show:
/// the guid, else the address. For moving what was kept under it.
- (NSString *)legacyIdentifier;
/// The duration in seconds, 0 if the feed gave none or it cannot be read.
- (NSTimeInterval)durationSeconds;

/// The episode as a property list, to be kept between launches.
- (NSDictionary *)propertyList;
/// An episode kept with -propertyList; nil if it has nothing to play.
+ (instancetype)episodeWithPropertyList:(NSDictionary *)plist;

/// Duration formatted as H:MM:SS / M:SS for display, from whatever form
/// the feed used; the raw string if it cannot be normalized.
- (NSString *)formattedDuration;

@end

#endif /* PodcastEpisode_h */
