/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentText.h"
#import "TorrentFormat.h"
#import "TorrentItem.h"

static NSString *Peers(NSInteger count)
{
  return count == 1 ? @"peer" : @"peers";
}

@implementation TorrentText

+ (NSString *)activityText: (TorrentItem *)item
{
  switch (item.activity)
    {
    case TorrentActivityStopped:
      return item.finished ? @"Finished" : @"Paused";
    case TorrentActivityCheckWait:
      return @"Queued for verification";
    case TorrentActivityCheck:
      return @"Verifying local data";
    case TorrentActivityDownloadWait:
      return @"Queued for download";
    case TorrentActivityDownload:
      return @"Downloading";
    case TorrentActivitySeedWait:
      return @"Queued for seeding";
    case TorrentActivitySeed:
      return @"Seeding";
    }
  return @"";
}

/* Downloading torrents, and seeding ones that stop at a ratio, say how long
 * that takes. */
static BOOL ShowsTimeLeft(TorrentItem *item)
{
  return [item isDownloading] || (item.seedRatioLimit >= 0 && [item isSeeding]);
}

+ (NSString *)progressText: (TorrentItem *)item
{
  NSMutableString *text = [NSMutableString string];
  BOOL hasLimit = item.seedRatioLimit >= 0;

  if (!item.hasMetadata)
    {
      [text appendFormat: @"Magnetized transfer - retrieving metadata (%@%%)",
             [TorrentFormat percentString: item.metadataPercentDone * 100.0]];
    }
  else if (![item isDone])
    {
      [text appendFormat: @"%@ of %@ (%@%%)",
             [TorrentFormat storageString: [item haveTotal]],
             [TorrentFormat storageString: item.sizeWhenDone],
             [TorrentFormat percentString: item.percentDone * 100.0]];
    }
  else if (![item isSeed])
    {
      [text appendFormat: @"%@ of %@ (%@%%), uploaded %@ (Ratio: %@",
             [TorrentFormat storageString: [item haveTotal]],
             [TorrentFormat storageString: item.totalSize],
             [TorrentFormat percentString: item.percentComplete * 100.0],
             [TorrentFormat storageString: item.uploadedEver],
             [TorrentFormat ratioString: item.ratio]];
      if (hasLimit)
        {
          [text appendFormat: @" Goal: %@", [TorrentFormat ratioString: item.seedRatioLimit]];
        }
      [text appendString: @")"];
    }
  else
    {
      [text appendFormat: @"%@, uploaded %@ (Ratio: %@",
             [TorrentFormat storageString: [item haveTotal]],
             [TorrentFormat storageString: item.uploadedEver],
             [TorrentFormat ratioString: item.ratio]];
      if (hasLimit)
        {
          [text appendFormat: @" Goal: %@", [TorrentFormat ratioString: item.seedRatioLimit]];
        }
      [text appendString: @")"];
    }

  if (ShowsTimeLeft(item))
    {
      if (item.eta >= 0)
        {
          [text appendFormat: @" - %@ left", [TorrentFormat timeString: item.eta]];
        }
      else
        {
          [text appendString: @" - Remaining time unknown"];
        }
    }
  return text;
}

static NSString *ShortTransferText(TorrentItem *item)
{
  BOOL down = item.hasMetadata && (item.webseedsSendingToUs > 0 || item.peersSendingToUs > 0);
  BOOL up = item.hasMetadata && item.peersGettingFromUs > 0;

  if (down)
    {
      return [NSString stringWithFormat: @"%@   %@",
               [TorrentFormat downloadSpeedString: item.downloadRate],
               [TorrentFormat uploadSpeedString: item.uploadRate]];
    }
  if (up)
    {
      return [TorrentFormat uploadSpeedString: item.uploadRate];
    }
  return @"";
}

+ (NSString *)shortStatusText: (TorrentItem *)item
{
  NSMutableString *text = [NSMutableString string];

  switch (item.activity)
    {
    case TorrentActivityCheck:
      [text appendFormat: @"Verifying local data (%@%% tested)",
             [TorrentFormat percentString: item.recheckProgress * 100.0]];
      break;
    case TorrentActivityDownload:
    case TorrentActivitySeed:
      [text appendFormat: @"%@    Ratio: %@", ShortTransferText(item), [TorrentFormat ratioString: item.ratio]];
      break;
    default:
      [text appendString: [self activityText: item]];
      break;
    }

  if (ShowsTimeLeft(item))
    {
      if (item.eta >= 0)
        {
          [text appendFormat: @"    %@ left", [TorrentFormat timeString: item.eta]];
        }
      else
        {
          [text appendString: @"    Remaining time unknown"];
        }
    }
  return [text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
}

+ (NSString *)statusText: (TorrentItem *)item
{
  NSMutableString *text = [NSMutableString string];

  if ([item hasError])
    {
      [text appendString: item.errorText];
    }
  else if (item.activity == TorrentActivityDownload)
    {
      if (!item.hasMetadata)
        {
          [text appendFormat: @"Downloading metadata from %ld %@ (%@%% done)",
                 (long)item.peersSendingToUs, Peers(item.peersSendingToUs),
                 [TorrentFormat percentString: item.metadataPercentDone * 100.0]];
        }
      else
        {
          NSInteger connected = item.peersConnected + item.webseedsSendingToUs;

          if (connected == 0)
            {
              [text appendFormat: @"Downloading from %ld %@",
                     (long)item.peersSendingToUs, Peers(item.peersSendingToUs)];
            }
          else
            {
              [text appendFormat: @"Downloading from %ld of %ld connected %@",
                     (long)item.peersSendingToUs, (long)connected, Peers(connected)];
            }
          if (item.webseedsSendingToUs > 0)
            {
              [text appendFormat: @" and %ld web %@", (long)item.webseedsSendingToUs,
                     item.webseedsSendingToUs == 1 ? @"seed" : @"seeds"];
            }
        }
    }
  else if (item.activity == TorrentActivitySeed)
    {
      if (item.peersConnected == 0)
        {
          [text appendFormat: @"Seeding to %ld %@",
                 (long)item.peersGettingFromUs, Peers(item.peersGettingFromUs)];
        }
      else
        {
          [text appendFormat: @"Seeding to %ld of %ld connected %@",
                 (long)item.peersGettingFromUs, (long)item.peersConnected, Peers(item.peersConnected)];
        }
    }
  else
    {
      [text appendString: [self shortStatusText: item]];
    }

  if (item.activity == TorrentActivityDownload || item.activity == TorrentActivitySeed)
    {
      NSString *transfer = ShortTransferText(item);

      if (transfer.length > 0)
        {
          [text appendFormat: @" - %@", transfer];
        }
    }
  return text;
}

@end
