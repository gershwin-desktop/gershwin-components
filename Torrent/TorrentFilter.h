/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

@class TorrentItem;

/* The values match Transmission's, and are stored in the defaults. */
typedef NS_ENUM(NSInteger, TorrentShowMode)
{
  TorrentShowAll,
  TorrentShowActive,
  TorrentShowDownloading,
  TorrentShowSeeding,
  TorrentShowPaused,
  TorrentShowFinished,
  TorrentShowVerifying,
  TorrentShowError,
  TorrentShowModeCount
};

typedef NS_ENUM(NSInteger, TorrentSortMode)
{
  TorrentSortByActivity,
  TorrentSortByAge,
  TorrentSortByETA,
  TorrentSortByName,
  TorrentSortByProgress,
  TorrentSortByQueue,
  TorrentSortByRatio,
  TorrentSortBySize,
  TorrentSortByState
};

/* What the filter bar and the View menu ask for, and the order of the list.
 * The order is Transmission's: its sort modes fall through to each other so
 * that equal torrents stay in a sensible order. */
@interface TorrentFilter : NSObject

@property (nonatomic, assign) TorrentShowMode showMode;
@property (nonatomic, copy) NSString *trackerName; /* nil: all trackers */
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) TorrentSortMode sortMode;
@property (nonatomic, assign) BOOL sortReversed;

- (BOOL)matches: (TorrentItem *)item;
- (NSArray<TorrentItem *> *)filteredAndSorted: (NSArray<TorrentItem *> *)items;

+ (BOOL)item: (TorrentItem *)item hasShowMode: (TorrentShowMode)mode;

/* The number of torrents each show mode holds, indexed by TorrentShowMode. */
+ (NSArray<NSNumber *> *)countsPerShowMode: (NSArray<TorrentItem *> *)items;

/* Tracker name to number of torrents using it. */
+ (NSDictionary<NSString *, NSNumber *> *)countsPerTracker: (NSArray<TorrentItem *> *)items;

@end
