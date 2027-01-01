/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "TorrentDetails.h"

@class TorrentItem;

typedef NS_ENUM(NSInteger, TorrentQueueMove)
{
  TorrentQueueMoveTop,
  TorrentQueueMoveUp,
  TorrentQueueMoveDown,
  TorrentQueueMoveBottom
};

/* What to add, and how: exactly one of path, link and metainfo is set. */
@interface TorrentAddRequest : NSObject
@property (nonatomic, copy) NSString *path;   /* a .torrent file */
@property (nonatomic, copy) NSString *link;   /* a magnet link */
@property (nonatomic, copy) NSData *metainfo; /* a downloaded .torrent */
@property (nonatomic, copy) NSString *downloadDirectory;
@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL trashSource;
@property (nonatomic, assign) TorrentPriority priority;
@property (nonatomic, copy) NSIndexSet *unwantedFiles;
@property (nonatomic, copy) NSIndexSet *highPriorityFiles;
@property (nonatomic, copy) NSIndexSet *lowPriorityFiles;
@end

/* A torrent session: the one in this process (TorrentEngine) or one reached
 * over RPC. Settings are named as in settings.json ("peer-port"). */
@protocol TorrentSession <NSObject>

/* "host:port" for a remote session, nil for the local one. */
- (NSString *)remoteName;

- (NSArray<TorrentItem *> *)snapshot;

/* nil when the torrent is gone. */
- (TorrentDetails *)detailsOfTorrent: (NSInteger)torrentID;

- (void)startTorrents: (NSArray<NSNumber *> *)ids;
- (void)startTorrentsNow: (NSArray<NSNumber *> *)ids;
- (void)stopTorrents: (NSArray<NSNumber *> *)ids;
- (void)verifyTorrents: (NSArray<NSNumber *> *)ids;
- (void)reannounceTorrents: (NSArray<NSNumber *> *)ids;
- (void)removeTorrents: (NSArray<NSNumber *> *)ids deleteData: (BOOL)deleteData;
- (void)moveTorrents: (NSArray<NSNumber *> *)ids inQueue: (TorrentQueueMove)move;
- (void)setLocation: (NSString *)directory
         ofTorrents: (NSArray<NSNumber *> *)ids
           moveData: (BOOL)move;

- (BOOL)addTorrent: (TorrentAddRequest *)request error: (NSError **)error;

/* Bytes free where downloads go, or -1 when unknown. */
- (long long)freeSpaceInDirectory: (NSString *)directory;

/* Keys are the RPC's torrent-set names ("uploadLimit", "seedRatioMode",
 * "peer-limit", "labels", "trackerList"). */
- (void)setTorrentOption: (NSString *)key value: (id)value forTorrents: (NSArray<NSNumber *> *)ids;
- (void)setFiles: (NSIndexSet *)files wanted: (BOOL)wanted ofTorrent: (NSInteger)torrentID;
- (void)setFiles: (NSIndexSet *)files priority: (TorrentPriority)priority ofTorrent: (NSInteger)torrentID;
- (void)renamePath: (NSString *)path ofTorrent: (NSInteger)torrentID to: (NSString *)name;

- (BOOL)boolSettingForKey: (NSString *)key;
- (NSInteger)integerSettingForKey: (NSString *)key;
- (double)doubleSettingForKey: (NSString *)key;
- (NSString *)stringSettingForKey: (NSString *)key;
- (void)setBoolSetting: (BOOL)value forKey: (NSString *)key;
- (void)setIntegerSetting: (NSInteger)value forKey: (NSString *)key;
- (void)setDoubleSetting: (double)value forKey: (NSString *)key;
- (void)setStringSetting: (NSString *)value forKey: (NSString *)key;

- (TorrentStats *)sessionStats;
- (TorrentStats *)cumulativeStats;

/* Both report on the main thread. */
- (void)testPortWithCompletion: (void (^)(BOOL open, NSString *errorText))completion;
- (void)updateBlocklistWithCompletion: (void (^)(NSInteger rules, NSString *errorText))completion;

- (void)shutdown;

@end
