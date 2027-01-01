/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

/* The values of libtransmission's tr_torrent_activity, repeated here so that
 * the window code and the remote session need no libtransmission headers. */
typedef NS_ENUM(NSInteger, TorrentActivity)
{
  TorrentActivityStopped = 0,
  TorrentActivityCheckWait = 1,
  TorrentActivityCheck = 2,
  TorrentActivityDownloadWait = 3,
  TorrentActivityDownload = 4,
  TorrentActivitySeedWait = 5,
  TorrentActivitySeed = 6
};

/* One torrent of the list: a plain snapshot, so that the views never touch the
 * engine's objects while libtransmission runs its own threads. Sizes are in
 * bytes, rates in kB/s, times in seconds since 1970 (0: never). */
@interface TorrentItem : NSObject

@property (nonatomic, assign) NSInteger torrentID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *hashString;
@property (nonatomic, copy) NSString *downloadDirectory;
@property (nonatomic, copy) NSString *errorText;
@property (nonatomic, copy) NSArray<NSString *> *trackerNames;

@property (nonatomic, assign) TorrentActivity activity;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) BOOL stalled;
@property (nonatomic, assign) BOOL hasMetadata;
@property (nonatomic, assign) BOOL isFolder;
@property (nonatomic, assign) BOOL canAnnounceNow;

@property (nonatomic, assign) unsigned long long totalSize;
@property (nonatomic, assign) unsigned long long sizeWhenDone;
@property (nonatomic, assign) unsigned long long leftUntilDone;
@property (nonatomic, assign) unsigned long long haveValid;
@property (nonatomic, assign) unsigned long long haveUnchecked;
@property (nonatomic, assign) unsigned long long uploadedEver;

/* 0.0 to 1.0, as libtransmission reports them. */
@property (nonatomic, assign) double percentDone;
@property (nonatomic, assign) double percentComplete;
@property (nonatomic, assign) double metadataPercentDone;
@property (nonatomic, assign) double recheckProgress;
@property (nonatomic, assign) double ratio;

/* The ratio seeding stops at; negative when the torrent seeds forever. */
@property (nonatomic, assign) double seedRatioLimit;

@property (nonatomic, assign) double downloadRate;
@property (nonatomic, assign) double uploadRate;
@property (nonatomic, assign) NSInteger peersConnected;
@property (nonatomic, assign) NSInteger peersSendingToUs;
@property (nonatomic, assign) NSInteger peersGettingFromUs;
@property (nonatomic, assign) NSInteger webseedsSendingToUs;

/* Seconds left; negative when libtransmission cannot tell. */
@property (nonatomic, assign) NSTimeInterval eta;
@property (nonatomic, assign) NSInteger queuePosition;
@property (nonatomic, assign) NSTimeInterval addedDate;

- (unsigned long long)haveTotal;
- (BOOL)isPaused;
- (BOOL)isDownloading;
- (BOOL)isSeeding;
- (BOOL)isQueued;
- (BOOL)isDone;
- (BOOL)isSeed;
- (BOOL)isVerifying;
- (BOOL)hasError;

@end
