/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentItem.h"

@implementation TorrentItem

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _name = @"";
      _hashString = @"";
      _downloadDirectory = @"";
      _errorText = @"";
      _trackerNames = @[];
      _hasMetadata = YES;
      _seedRatioLimit = -1;
      _eta = -1;
    }
  return self;
}

- (unsigned long long)haveTotal
{
  return _haveValid + _haveUnchecked;
}

- (BOOL)isPaused
{
  return _activity == TorrentActivityStopped;
}

- (BOOL)isDownloading
{
  return _activity == TorrentActivityDownload;
}

- (BOOL)isSeeding
{
  return _activity == TorrentActivitySeed;
}

- (BOOL)isQueued
{
  return _activity == TorrentActivityDownloadWait || _activity == TorrentActivitySeedWait;
}

- (BOOL)isDone
{
  return _leftUntilDone == 0;
}

- (BOOL)isSeed
{
  return _haveValid >= _totalSize;
}

- (BOOL)isVerifying
{
  return _activity == TorrentActivityCheck;
}

- (BOOL)hasError
{
  return _errorText.length > 0;
}

@end
