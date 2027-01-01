/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentFormat.h"
#import "TorrentItem.h"
#import "TorrentText.h"

static TorrentItem *Item(TorrentActivity activity)
{
  TorrentItem *item = [[TorrentItem alloc] init];
  item.activity = activity;
  item.totalSize = 20000000;
  item.sizeWhenDone = 20000000;
  item.metadataPercentDone = 1.0;
  return item;
}

int main(void)
{
  @autoreleasepool
    {
      PASS_EQUAL([TorrentFormat storageString: 0], @"None", "nothing is None");
      PASS_EQUAL([TorrentFormat storageString: 999], @"999 B", "bytes");
      PASS_EQUAL([TorrentFormat storageString: 1500], @"1.50 kB", "two decimals below 100");
      PASS_EQUAL([TorrentFormat storageString: 250400000], @"250.4 MB", "one decimal from 100");
      PASS_EQUAL([TorrentFormat storageString: 2000000000], @"2 GB", "whole numbers stay whole");
      PASS_EQUAL([TorrentFormat speedString: 1500], @"1.50 MB/s", "speed");
      PASS_EQUAL([TorrentFormat percentString: 99.999], @"99.9", "never rounds up to done");
      PASS_EQUAL([TorrentFormat percentString: 3.4567], @"3.45", "small percentages");
      PASS_EQUAL([TorrentFormat percentString: 100], @"100", "done");
      PASS_EQUAL([TorrentFormat ratioString: -1], @"None", "no ratio");
      PASS_EQUAL([TorrentFormat ratioString: -2], @"\u221E", "infinite ratio");
      PASS_EQUAL([TorrentFormat timeString: 1], @"1 second", "singular");
      PASS_EQUAL([TorrentFormat timeString: 7300], @"2 hours", "largest unit");
      PASS_EQUAL([TorrentFormat dateString: 0], @"Never", "no date");
      PASS_EQUAL([TorrentFormat timeOfDayString: 545], @"09:05", "time of day");
      PASS([TorrentFormat minutesFromTimeOfDay: @"9:05"] == 545, "parsed time");
      PASS([TorrentFormat minutesFromTimeOfDay: @"24:00"] == -1
           && [TorrentFormat minutesFromTimeOfDay: @"9"] == -1
           && [TorrentFormat minutesFromTimeOfDay: @"9:05x"] == -1, "rejected times");

      TorrentItem *item = Item(TorrentActivityDownload);
      item.haveValid = 10000000;
      item.leftUntilDone = 10000000;
      item.percentDone = 0.5;
      item.eta = 180;
      PASS_EQUAL([TorrentText progressText: item], @"10 MB of 20 MB (50.0%) - 3 minutes left",
                 "downloading progress");
      item.eta = -2;
      PASS_EQUAL([TorrentText progressText: item], @"10 MB of 20 MB (50.0%) - Remaining time unknown",
                 "unknown time");

      item.peersConnected = 5;
      item.peersSendingToUs = 2;
      item.downloadRate = 1000;
      item.uploadRate = 10;
      PASS_EQUAL([TorrentText statusText: item],
                 @"Downloading from 2 of 5 connected peers - \u25BC 1 MB/s   \u25B2 10 kB/s",
                 "downloading status");

      item.peersConnected = 0;
      item.peersSendingToUs = 1;
      item.downloadRate = 0;
      item.uploadRate = 0;
      PASS_EQUAL([TorrentText statusText: item], @"Downloading from 1 peer - \u25BC 0 kB/s   \u25B2 0 kB/s",
                 "a single peer");

      item.errorText = @"Tracker gave an error";
      item.peersSendingToUs = 0;
      PASS_EQUAL([TorrentText statusText: item], @"Tracker gave an error", "errors replace the status");

      item = Item(TorrentActivityDownload);
      item.hasMetadata = NO;
      item.metadataPercentDone = 0.25;
      PASS_EQUAL([TorrentText progressText: item],
                 @"Magnetized transfer - retrieving metadata (25.0%) - Remaining time unknown",
                 "magnet");

      item = Item(TorrentActivitySeed);
      item.haveValid = 20000000;
      item.uploadedEver = 40000000;
      item.ratio = 2;
      item.seedRatioLimit = 3;
      item.eta = 60;
      item.peersConnected = 3;
      item.peersGettingFromUs = 1;
      item.uploadRate = 25;
      PASS_EQUAL([TorrentText progressText: item],
                 @"20 MB, uploaded 40 MB (Ratio: 2.00 Goal: 3.00) - 1 minute left", "seeding with a goal");
      PASS_EQUAL([TorrentText statusText: item],
                 @"Seeding to 1 of 3 connected peers - \u25B2 25 kB/s", "seeding status");
      PASS_EQUAL([TorrentText shortStatusText: item], @"\u25B2 25 kB/s    Ratio: 2.00    1 minute left",
                 "compact seeding");

      item = Item(TorrentActivityStopped);
      item.haveValid = 5000000;
      item.leftUntilDone = 15000000;
      item.percentDone = 0.25;
      PASS_EQUAL([TorrentText statusText: item], @"Paused", "paused");
      item.finished = YES;
      PASS_EQUAL([TorrentText statusText: item], @"Finished", "finished");

      item = Item(TorrentActivityCheck);
      item.recheckProgress = 0.5;
      PASS_EQUAL([TorrentText statusText: item], @"Verifying local data (50.0% tested)", "verifying");
    }
  return 0;
}
