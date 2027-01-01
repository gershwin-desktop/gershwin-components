/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

@class TorrentItem;

/* The values are libtransmission's tr_priority_t, and the RPC's. */
typedef NS_ENUM(NSInteger, TorrentPriority)
{
  TorrentPriorityLow = -1,
  TorrentPriorityNormal = 0,
  TorrentPriorityHigh = 1
};

/* The values are libtransmission's tr_ratiolimit and tr_idlelimit. */
typedef NS_ENUM(NSInteger, TorrentLimitMode)
{
  TorrentLimitGlobal = 0,
  TorrentLimitSingle = 1,
  TorrentLimitUnlimited = 2
};

@interface TorrentFile : NSObject
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, copy) NSString *name; /* path inside the torrent */
@property (nonatomic, assign) unsigned long long length;
@property (nonatomic, assign) unsigned long long have;
@property (nonatomic, assign) BOOL wanted;
@property (nonatomic, assign) TorrentPriority priority;
@end

@interface TorrentPeer : NSObject
@property (nonatomic, copy) NSString *address;
@property (nonatomic, copy) NSString *client;
@property (nonatomic, copy) NSString *flags;
@property (nonatomic, assign) BOOL encrypted;
@property (nonatomic, assign) double progress; /* 0.0 to 1.0 */
@property (nonatomic, assign) double downloadRate; /* kB/s, to us */
@property (nonatomic, assign) double uploadRate;
@end

@interface TorrentTracker : NSObject
@property (nonatomic, copy) NSString *announce;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, assign) NSInteger tier;
@property (nonatomic, assign) BOOL backup;
@property (nonatomic, assign) BOOL hasAnnounced;
@property (nonatomic, assign) BOOL announcing;
@property (nonatomic, assign) BOOL announceQueued;
@property (nonatomic, assign) BOOL announceSucceeded;
@property (nonatomic, assign) BOOL announceTimedOut;
@property (nonatomic, copy) NSString *announceResult;
@property (nonatomic, assign) NSInteger peerCount;
@property (nonatomic, assign) NSTimeInterval lastAnnounceTime;
@property (nonatomic, assign) NSTimeInterval nextAnnounceTime;
@property (nonatomic, assign) BOOL hasScraped;
@property (nonatomic, assign) BOOL scrapeSucceeded;
@property (nonatomic, copy) NSString *scrapeResult;
@property (nonatomic, assign) NSTimeInterval lastScrapeTime;
@property (nonatomic, assign) NSInteger seederCount;
@property (nonatomic, assign) NSInteger leecherCount;
@property (nonatomic, assign) NSInteger downloadCount;
@end

/* Everything the properties window shows about one torrent, on top of the list
 * entry it starts from. */
@interface TorrentDetails : NSObject
@property (nonatomic, strong) TorrentItem *item;

@property (nonatomic, copy) NSString *comment;
@property (nonatomic, copy) NSString *creator;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, copy) NSString *magnetLink;
@property (nonatomic, assign) BOOL isPrivate;
@property (nonatomic, assign) NSTimeInterval dateCreated;
@property (nonatomic, assign) unsigned long long pieceSize;
@property (nonatomic, assign) unsigned long long pieceCount;
@property (nonatomic, assign) unsigned long long desiredAvailable;
@property (nonatomic, assign) unsigned long long downloadedEver;
@property (nonatomic, assign) unsigned long long corruptEver;
@property (nonatomic, assign) NSTimeInterval startDate;
@property (nonatomic, assign) NSTimeInterval activityDate;

@property (nonatomic, assign) BOOL honorsSessionLimits;
@property (nonatomic, assign) BOOL downloadLimited;
@property (nonatomic, assign) NSInteger downloadLimit;
@property (nonatomic, assign) BOOL uploadLimited;
@property (nonatomic, assign) NSInteger uploadLimit;
@property (nonatomic, assign) TorrentPriority bandwidthPriority;
@property (nonatomic, assign) TorrentLimitMode ratioMode;
@property (nonatomic, assign) double ratioLimit;
@property (nonatomic, assign) TorrentLimitMode idleMode;
@property (nonatomic, assign) NSInteger idleLimit;
@property (nonatomic, assign) NSInteger peerLimit;
@property (nonatomic, copy) NSArray<NSString *> *labels;
@property (nonatomic, copy) NSString *trackerList; /* one per line, tiers apart */

@property (nonatomic, copy) NSArray<TorrentFile *> *files;
@property (nonatomic, copy) NSArray<TorrentPeer *> *peers;
@property (nonatomic, copy) NSArray<TorrentTracker *> *trackers;
@end

/* Transfer totals, for the statistics window and the status bar. */
@interface TorrentStats : NSObject
@property (nonatomic, assign) double ratio;
@property (nonatomic, assign) unsigned long long uploaded;
@property (nonatomic, assign) unsigned long long downloaded;
@property (nonatomic, assign) unsigned long long secondsActive;
@property (nonatomic, assign) unsigned long long sessionCount;
@end
