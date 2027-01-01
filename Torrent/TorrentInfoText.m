/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentInfoText.h"
#import "TorrentDetails.h"
#import "TorrentFormat.h"
#import "TorrentItem.h"
#import "TorrentText.h"

static NSString *const kNone = @"None";
static NSString *const kMixed = @"Mixed";

@implementation TorrentInfoText

/* The one value all torrents share, or "Mixed". */
static NSString *Shared(NSArray<TorrentDetails *> *torrents, NSString *(^value)(TorrentDetails *))
{
  NSString *baseline = value(torrents.firstObject);

  for (TorrentDetails *details in torrents)
    {
      if (![value(details) isEqualToString: baseline])
        {
          return kMixed;
        }
    }
  return baseline;
}

static NSString *StateText(NSArray<TorrentDetails *> *torrents)
{
  TorrentActivity baseline = torrents.firstObject.item.activity;
  BOOL mixed = NO;
  BOOL paused = YES;
  BOOL finished = YES;

  for (TorrentDetails *details in torrents)
    {
      mixed = mixed || details.item.activity != baseline;
      paused = paused && [details.item isPaused];
      finished = finished && details.item.finished;
    }
  if (mixed)
    {
      return kMixed;
    }
  if (finished)
    {
      return @"Finished";
    }
  if (paused)
    {
      return @"Paused";
    }
  return [TorrentText activityText: torrents.firstObject.item];
}

static NSString *HaveText(NSArray<TorrentDetails *> *torrents, unsigned long long *size, unsigned long long *available)
{
  unsigned long long verified = 0;
  unsigned long long unverified = 0;
  unsigned long long left = 0;

  for (TorrentDetails *details in torrents)
    {
      TorrentItem *item = details.item;
      if (!item.hasMetadata)
        {
          continue;
        }
      unverified += item.haveUnchecked;
      verified += item.haveValid;
      *size += item.sizeWhenDone;
      left += item.leftUntilDone;
      *available += item.sizeWhenDone - item.leftUntilDone + item.haveUnchecked + details.desiredAvailable;
    }
  double done = *size == 0 ? 100.0 : 100.0 * (double)(*size - left) / (double)*size;
  NSString *percent = [TorrentFormat percentString: done];

  if (unverified == 0 && left == 0)
    {
      return [NSString stringWithFormat: @"%@ (100%%)", [TorrentFormat storageString: verified]];
    }
  if (unverified == 0)
    {
      return [NSString stringWithFormat: @"%@ of %@ (%@%%)", [TorrentFormat storageString: verified],
               [TorrentFormat storageString: *size], percent];
    }
  return [NSString stringWithFormat: @"%@ of %@ (%@%%), %@ Unverified",
           [TorrentFormat storageString: verified + unverified], [TorrentFormat storageString: *size],
           percent, [TorrentFormat storageString: unverified]];
}

static NSString *RunningText(NSArray<TorrentDetails *> *torrents, NSString *state, NSTimeInterval now)
{
  NSTimeInterval baseline = torrents.firstObject.startDate;
  BOOL paused = YES;

  for (TorrentDetails *details in torrents)
    {
      if (details.startDate != baseline)
        {
          baseline = 0;
        }
      paused = paused && [details.item isPaused];
    }
  if (paused)
    {
      return state;
    }
  return baseline == 0 ? kMixed : [TorrentFormat timeString: now - baseline];
}

static NSString *RemainingText(NSArray<TorrentDetails *> *torrents)
{
  double baseline = torrents.firstObject.item.eta;

  for (TorrentDetails *details in torrents)
    {
      if (details.item.eta != baseline)
        {
          return kMixed;
        }
    }
  return baseline < 0 ? @"Unknown" : [TorrentFormat timeString: baseline];
}

static NSString *ActivityText(NSArray<TorrentDetails *> *torrents, NSTimeInterval now)
{
  NSTimeInterval latest = 0;

  for (TorrentDetails *details in torrents)
    {
      latest = MAX(latest, details.activityDate);
    }
  if (latest == 0)
    {
      return kNone;
    }
  return now - latest < 5 ? @"Active now"
    : [NSString stringWithFormat: @"%@ ago", [TorrentFormat timeString: now - latest]];
}

static NSString *SizeText(NSArray<TorrentDetails *> *torrents)
{
  unsigned long long pieces = 0;
  unsigned long long size = 0;
  unsigned long long pieceSize = torrents.firstObject.pieceSize;

  for (TorrentDetails *details in torrents)
    {
      pieces += details.pieceCount;
      size += details.item.totalSize;
      if (details.pieceSize != pieceSize)
        {
          pieceSize = 0;
        }
    }
  if (size == 0)
    {
      return kNone;
    }
  if (pieceSize > 0)
    {
      return [NSString stringWithFormat: @"%@ (%llu piece%@ @ %@)", [TorrentFormat storageString: size],
               pieces, pieces == 1 ? @"" : @"s", [TorrentFormat storageString: pieceSize]];
    }
  return [NSString stringWithFormat: @"%@ (%llu piece%@)", [TorrentFormat storageString: size],
           pieces, pieces == 1 ? @"" : @"s"];
}

+ (NSDictionary<NSString *, NSString *> *)valuesForDetails: (NSArray<TorrentDetails *> *)torrents
                                                       now: (NSTimeInterval)now
{
  if (torrents.count == 0)
    {
      NSMutableDictionary *empty = [NSMutableDictionary dictionary];
      for (NSString *key in @[@"have", @"availability", @"uploaded", @"downloaded", @"state", @"running",
                              @"remaining", @"activity", @"error", @"size", @"location", @"hash",
                              @"privacy", @"origin", @"added"])
        {
          empty[key] = kNone;
        }
      empty[@"comment"] = @"";
      empty[@"labels"] = @"";
      return empty;
    }

  unsigned long long size = 0;
  unsigned long long available = 0;
  NSString *have = HaveText(torrents, &size, &available);
  NSString *state = StateText(torrents);
  unsigned long long downloaded = 0;
  unsigned long long corrupt = 0;
  unsigned long long uploaded = 0;
  unsigned long long wanted = 0;

  for (TorrentDetails *details in torrents)
    {
      downloaded += details.downloadedEver;
      corrupt += details.corruptEver;
      uploaded += details.item.uploadedEver;
      wanted += details.item.sizeWhenDone;
    }
  /* As libtransmission: -1 for nothing to compare, -2 for infinity. */
  double ratio = wanted > 0 ? (double)uploaded / (double)wanted : (uploaded > 0 ? -2 : -1);

  NSString *downloadedText = [TorrentFormat storageString: downloaded];
  if (corrupt != 0)
    {
      downloadedText = [NSString stringWithFormat: @"%@ (+%@ discarded after failed checksum)",
                         downloadedText, [TorrentFormat storageString: corrupt]];
    }

  NSString *error = Shared(torrents, ^NSString *(TorrentDetails *details) {
    return details.item.errorText;
  });

  return @{
    @"have": have,
    @"availability": size == 0 ? kNone : [NSString stringWithFormat: @"%@%%",
        [TorrentFormat percentString: 100.0 * (double)available / (double)size]],
    @"uploaded": [NSString stringWithFormat: @"%@ (Ratio: %@)", [TorrentFormat storageString: uploaded],
        [TorrentFormat ratioString: ratio]],
    @"downloaded": downloadedText,
    @"state": state,
    @"running": RunningText(torrents, state, now),
    @"remaining": RemainingText(torrents),
    @"activity": ActivityText(torrents, now),
    @"error": error.length > 0 ? error : kNone,
    @"size": SizeText(torrents),
    @"location": Shared(torrents, ^NSString *(TorrentDetails *details) {
      return details.item.downloadDirectory;
    }),
    @"hash": torrents.count > 1 ? kMixed : torrents.firstObject.item.hashString,
    @"privacy": Shared(torrents, ^NSString *(TorrentDetails *details) {
      return details.isPrivate ? @"Private to this tracker -- DHT and PEX disabled" : @"Public torrent";
    }),
    @"origin": Shared(torrents, ^NSString *(TorrentDetails *details) {
      NSString *creator = details.creator;
      if (details.dateCreated <= 0)
        {
          return creator.length == 0 ? @"N/A" : [@"Created by " stringByAppendingString: creator];
        }
      NSString *date = [TorrentFormat dateString: details.dateCreated];
      return creator.length == 0 ? [@"Created on " stringByAppendingString: date]
        : [NSString stringWithFormat: @"Created by %@ on %@", creator, date];
    }),
    @"added": Shared(torrents, ^NSString *(TorrentDetails *details) {
      return details.item.addedDate <= 0 ? @"N/A" : [TorrentFormat dateString: details.item.addedDate];
    }),
    @"comment": Shared(torrents, ^NSString *(TorrentDetails *details) {
      return details.comment;
    }),
    @"labels": Shared(torrents, ^NSString *(TorrentDetails *details) {
      return [details.labels componentsJoinedByString: @", "];
    }),
  };
}

static NSString *Rounded(NSTimeInterval seconds)
{
  long long whole = (long long)seconds;
  if (whole > 60)
    {
      whole -= whole % 60;
    }
  return [TorrentFormat timeString: whole];
}

static NSString *Peers(NSInteger count, NSString *noun)
{
  return [NSString stringWithFormat: @"%ld %@%@", (long)count, noun, count == 1 ? @"" : @"s"];
}

+ (NSString *)trackerText: (TorrentTracker *)tracker showMore: (BOOL)more now: (NSTimeInterval)now
{
  NSMutableArray<NSString *> *lines = [NSMutableArray array];

  if (tracker.backup)
    {
      return @"";
    }
  if (tracker.hasAnnounced)
    {
      NSString *since = Rounded(now - tracker.lastAnnounceTime);
      if (tracker.announceSucceeded)
        {
          [lines addObject: [NSString stringWithFormat: @"Got a list of %@ %@ ago",
                              Peers(tracker.peerCount, @"peer"), since]];
        }
      else if (tracker.announceTimedOut)
        {
          [lines addObject: [NSString stringWithFormat: @"Peer list request timed out %@ ago; will retry", since]];
        }
      else
        {
          [lines addObject: [NSString stringWithFormat: @"Got an error \"%@\" %@ ago",
                              tracker.announceResult, since]];
        }
    }
  if (tracker.announcing)
    {
      [lines addObject: @"Asking for more peers now..."];
    }
  else if (tracker.announceQueued)
    {
      [lines addObject: @"Queued to ask for more peers"];
    }
  else if (tracker.nextAnnounceTime > 0)
    {
      [lines addObject: [NSString stringWithFormat: @"Asking for more peers in %@",
                          Rounded(tracker.nextAnnounceTime - now)]];
    }
  else
    {
      [lines addObject: @"No updates scheduled"];
    }

  if (more && tracker.hasScraped)
    {
      NSString *since = Rounded(now - tracker.lastScrapeTime);
      if (!tracker.scrapeSucceeded)
        {
          [lines addObject: [NSString stringWithFormat: @"Got a scrape error \"%@\" %@ ago",
                              tracker.scrapeResult, since]];
        }
      else if (tracker.seederCount >= 0 && tracker.leecherCount >= 0)
        {
          [lines addObject: [NSString stringWithFormat: @"Tracker had %@ and %@ %@ ago",
                              Peers(tracker.seederCount, @"seeder"), Peers(tracker.leecherCount, @"leecher"), since]];
        }
      else
        {
          [lines addObject: [NSString stringWithFormat:
                              @"Tracker had no information on peer counts %@ ago", since]];
        }
    }
  return [lines componentsJoinedByString: @"\n"];
}

@end
