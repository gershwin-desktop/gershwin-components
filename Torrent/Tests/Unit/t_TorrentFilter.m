/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentFilter.h"
#import "TorrentItem.h"

static TorrentItem *Item(NSString *name, TorrentActivity activity)
{
  TorrentItem *item = [[TorrentItem alloc] init];
  item.name = name;
  item.hashString = [@"hash-" stringByAppendingString: name];
  item.activity = activity;
  item.metadataPercentDone = 1;
  return item;
}

static NSString *Names(NSArray<TorrentItem *> *items)
{
  NSMutableArray *names = [NSMutableArray array];
  for (TorrentItem *item in items)
    {
      [names addObject: item.name];
    }
  return [names componentsJoinedByString: @","];
}

int main(void)
{
  @autoreleasepool
    {
      TorrentItem *alpha = Item(@"alpha", TorrentActivityStopped);
      TorrentItem *beta = Item(@"Beta", TorrentActivityDownload);
      TorrentItem *gamma = Item(@"gamma", TorrentActivitySeed);
      alpha.sizeWhenDone = 3;
      beta.sizeWhenDone = 1;
      gamma.sizeWhenDone = 2;
      alpha.queuePosition = 2;
      beta.queuePosition = 0;
      gamma.queuePosition = 1;
      beta.peersSendingToUs = 1;
      beta.trackerNames = @[@"one"];
      gamma.trackerNames = @[@"one", @"two"];
      gamma.errorText = @"broken";
      alpha.finished = YES;
      beta.eta = 100;
      gamma.eta = 50;
      alpha.eta = -1;
      NSArray *all = @[gamma, alpha, beta];

      TorrentFilter *filter = [[TorrentFilter alloc] init];
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"alpha,Beta,gamma",
                 "by name, ignoring case");
      filter.sortReversed = YES;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma,Beta,alpha", "reversed");
      filter.sortReversed = NO;

      filter.sortMode = TorrentSortBySize;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"alpha,gamma,Beta", "largest first");
      filter.sortMode = TorrentSortByQueue;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"Beta,gamma,alpha", "queue order");
      filter.sortMode = TorrentSortByETA;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma,Beta,alpha", "soonest first, unknown last");
      filter.sortMode = TorrentSortByState;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma,Beta,alpha", "paused last");
      filter.sortMode = TorrentSortByName;

      filter.showMode = TorrentShowActive;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"Beta", "active");
      filter.showMode = TorrentShowFinished;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"alpha", "finished");
      filter.showMode = TorrentShowError;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma", "error");
      filter.showMode = TorrentShowPaused;
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"alpha", "paused");
      filter.showMode = TorrentShowAll;
      filter.trackerName = @"two";
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma", "tracker");
      filter.trackerName = nil;
      filter.text = @"ET";
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"Beta", "name search");
      filter.text = @"hash-g";
      PASS_EQUAL(Names([filter filteredAndSorted: all]), @"gamma", "hash search");

      NSArray *counts = [TorrentFilter countsPerShowMode: all];
      PASS([counts[TorrentShowAll] integerValue] == 3 && [counts[TorrentShowSeeding] integerValue] == 1,
           "counts per show mode");
      PASS([[TorrentFilter countsPerTracker: all][@"one"] integerValue] == 2, "counts per tracker");
    }
  return 0;
}
