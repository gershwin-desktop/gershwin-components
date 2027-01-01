/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentFilter.h"
#import "TorrentItem.h"

@implementation TorrentFilter

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _sortMode = TorrentSortByName;
      _text = @"";
    }
  return self;
}

+ (BOOL)item: (TorrentItem *)item hasShowMode: (TorrentShowMode)mode
{
  switch (mode)
    {
    case TorrentShowActive:
      return item.peersGettingFromUs > 0 || item.peersSendingToUs > 0 || [item isVerifying];
    case TorrentShowDownloading:
      return [item isDownloading] || item.activity == TorrentActivityDownloadWait;
    case TorrentShowError:
      return [item hasError];
    case TorrentShowFinished:
      return item.finished;
    case TorrentShowPaused:
      return [item isPaused];
    case TorrentShowSeeding:
      return [item isSeeding] || item.activity == TorrentActivitySeedWait;
    case TorrentShowVerifying:
      return [item isVerifying] || item.activity == TorrentActivityCheckWait;
    default:
      return YES;
    }
}

- (BOOL)matches: (TorrentItem *)item
{
  if (![TorrentFilter item: item hasShowMode: _showMode])
    {
      return NO;
    }
  if (_trackerName.length > 0 && ![item.trackerNames containsObject: _trackerName])
    {
      return NO;
    }
  if (_text.length > 0
      && [item.name rangeOfString: _text options: NSCaseInsensitiveSearch].location == NSNotFound
      && [item.hashString rangeOfString: _text options: NSCaseInsensitiveSearch].location == NSNotFound)
    {
      return NO;
    }
  return YES;
}

static int Compare(double a, double b)
{
  return a < b ? -1 : (a > b ? 1 : 0);
}

/* Libtransmission's ratios: -1 is none and -2 infinite, which beats all. */
static int CompareRatio(double a, double b)
{
  if (a == b)
    {
      return 0;
    }
  if (a == -2 || b == -2)
    {
      return a == -2 ? 1 : -1;
    }
  return Compare(a, b);
}

/* Unknown times sort after every known one, as in Transmission. */
static int CompareETA(double a, double b)
{
  BOOL knownA = a >= 0;
  BOOL knownB = b >= 0;

  if (knownA != knownB)
    {
      return knownA ? 1 : -1;
    }
  return knownA ? -Compare(a, b) : 0;
}

static int CompareSeedProgress(TorrentItem *a, TorrentItem *b)
{
  double goalA = a.seedRatioLimit;
  double goalB = b.seedRatioLimit;

  if (goalA < 0 || goalB < 0)
    {
      return 0;
    }
  return Compare(goalA > 0 ? a.ratio / goalA : 1, goalB > 0 ? b.ratio / goalB : 1);
}

/* Positive when a belongs before b in the default (descending) order. */
- (int)rank: (TorrentItem *)a against: (TorrentItem *)b
{
  int value = 0;

  switch (_sortMode)
    {
    case TorrentSortByQueue:
      value = -Compare(a.queuePosition, b.queuePosition);
      break;
    case TorrentSortBySize:
      value = Compare(a.sizeWhenDone, b.sizeWhenDone);
      break;
    case TorrentSortByAge:
      value = Compare(a.addedDate, b.addedDate);
      break;
    case TorrentSortByActivity:
      value = Compare(a.downloadRate + a.uploadRate, b.downloadRate + b.uploadRate);
      if (value == 0)
        {
          value = Compare(a.peersGettingFromUs + a.webseedsSendingToUs, b.peersGettingFromUs + b.webseedsSendingToUs);
        }
      /* falls through */
    case TorrentSortByState:
      if (value == 0)
        {
          value = -Compare([a isPaused], [b isPaused]);
        }
      if (value == 0)
        {
          value = Compare(a.activity, b.activity);
        }
      if (value == 0)
        {
          value = -Compare(a.queuePosition, b.queuePosition);
        }
      if (value == 0)
        {
          value = Compare([a hasError], [b hasError]);
        }
      /* falls through */
    case TorrentSortByProgress:
      if (value == 0)
        {
          value = Compare(a.metadataPercentDone, b.metadataPercentDone);
        }
      if (value == 0)
        {
          value = Compare(a.percentComplete, b.percentComplete);
        }
      if (value == 0)
        {
          value = CompareSeedProgress(a, b);
        }
      if (value == 0)
        {
          value = -Compare(a.queuePosition, b.queuePosition);
        }
      /* falls through */
    case TorrentSortByRatio:
      if (value == 0)
        {
          value = CompareRatio(a.ratio, b.ratio);
        }
      break;
    case TorrentSortByETA:
      value = CompareETA(a.eta, b.eta);
      break;
    case TorrentSortByName:
      break;
    }

  if (value == 0)
    {
      value = -(int)[a.name caseInsensitiveCompare: b.name];
    }
  if (value == 0)
    {
      value = (int)[a.hashString compare: b.hashString];
    }
  return value;
}

- (NSArray<TorrentItem *> *)filteredAndSorted: (NSArray<TorrentItem *> *)items
{
  NSMutableArray<TorrentItem *> *shown = [NSMutableArray array];

  for (TorrentItem *item in items)
    {
      if ([self matches: item])
        {
          [shown addObject: item];
        }
    }
  /* Transmission sorts descending unless "Reverse Sort Order" is set. */
  BOOL ascending = _sortReversed;
  [shown sortUsingComparator: ^NSComparisonResult(TorrentItem *a, TorrentItem *b) {
    int rank = [self rank: a against: b];

    if (ascending)
      {
        rank = -rank;
      }
    return rank > 0 ? NSOrderedAscending : (rank < 0 ? NSOrderedDescending : NSOrderedSame);
  }];
  return shown;
}

+ (NSArray<NSNumber *> *)countsPerShowMode: (NSArray<TorrentItem *> *)items
{
  NSMutableArray<NSNumber *> *counts = [NSMutableArray array];

  for (TorrentShowMode mode = TorrentShowAll; mode < TorrentShowModeCount; mode++)
    {
      NSUInteger count = 0;

      for (TorrentItem *item in items)
        {
          if ([self item: item hasShowMode: mode])
            {
              count++;
            }
        }
      [counts addObject: @(count)];
    }
  return counts;
}

+ (NSDictionary<NSString *, NSNumber *> *)countsPerTracker: (NSArray<TorrentItem *> *)items
{
  NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];

  for (TorrentItem *item in items)
    {
      for (NSString *name in item.trackerNames)
        {
          counts[name] = @(counts[name].integerValue + 1);
        }
    }
  return counts;
}

@end
