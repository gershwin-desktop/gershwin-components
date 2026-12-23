/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastShowSettings_h
#define PodcastShowSettings_h

#import <Foundation/Foundation.h>

@class PodcastEpisode;

/// How often subscriptions are checked for new episodes.
typedef enum {
    PodcastRefreshManually = 0,
    PodcastRefreshHourly,
    PodcastRefreshDaily,
    PodcastRefreshWeekly
} PodcastRefreshInterval;

typedef enum {
    /// As often as the preference says
    PodcastCheckDefault = 0,
    /// Only when asked (Refresh)
    PodcastCheckNever
} PodcastCheckMode;

typedef enum {
    /// As the application's preference says
    PodcastDownloadDefault = 0,
    PodcastDownloadNone,
    /// The newest of the episodes that came out
    PodcastDownloadLatest,
    PodcastDownloadAllNew
} PodcastDownloadMode;

typedef enum {
    PodcastKeepAll = 0,
    /// The downloads of the newest keepCount episodes
    PodcastKeepLast,
    /// Downloads go once played
    PodcastKeepUnplayed
} PodcastKeepMode;

/**
 * PodcastShowSettings
 *
 * What a subscriber chose for one show: whether it is checked for new
 * episodes, which of them are downloaded on their own, which downloads
 * are kept. The rules that follow from them are here too, so that every
 * application with podcasts applies them the same way.
 */
@interface PodcastShowSettings : NSObject <NSCopying>
{
@private
    PodcastCheckMode _check;
    PodcastDownloadMode _download;
    PodcastKeepMode _keep;
    NSUInteger _keepCount;
    NSUInteger _deletePlayedAfterDays;
}

@property (nonatomic, assign) PodcastCheckMode check;
@property (nonatomic, assign) PodcastDownloadMode download;
@property (nonatomic, assign) PodcastKeepMode keep;
/// How many episodes PodcastKeepLast keeps (at least 1, 5 unless set)
@property (nonatomic, assign) NSUInteger keepCount;
/// Days after which a played episode's download goes, 0 for never
@property (nonatomic, assign) NSUInteger deletePlayedAfterDays;

/// Everything as the preferences say.
+ (instancetype)defaultSettings;
- (BOOL)isDefault;

- (NSDictionary *)propertyList;
/// Settings kept with -propertyList; the defaults for anything unknown.
+ (instancetype)settingsWithPropertyList:(NSDictionary *)plist;

/// Of the episodes that just came out (newest first), those to download
/// now; FALLBACK stands for PodcastDownloadDefault.
- (NSArray *)episodesToDownloadAmong:(NSArray *)newEpisodes fallback:(PodcastDownloadMode)fallback;

/// Of the show's episodes (newest first), those whose downloads are no
/// longer kept, at NOW. PLAYEDDATE gives when an episode was played, nil
/// if not known.
- (NSArray *)downloadsToRemoveAmong:(NSArray *)episodes
                         downloaded:(BOOL (^)(PodcastEpisode *episode))downloaded
                             played:(BOOL (^)(PodcastEpisode *episode))played
                         playedDate:(NSDate *(^)(PodcastEpisode *episode))playedDate
                             atDate:(NSDate *)now;

@end

/// The seconds between checks, 0 for PodcastRefreshManually.
NSTimeInterval PodcastRefreshSeconds(PodcastRefreshInterval interval);

/// Whether a show checked last at LASTCHECK (nil: never) is to be checked
/// again at NOW.
BOOL PodcastRefreshIsDue(PodcastRefreshInterval interval, PodcastShowSettings *settings,
                         NSDate *lastCheck, NSDate *now);

#endif /* PodcastShowSettings_h */
