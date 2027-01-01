/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

@class TorrentFile;

/* What a .torrent file says before it is added: the Open Options window shows
 * it, for the local and the remote session alike. */
@interface TorrentMetainfo : NSObject

@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *comment;
@property (nonatomic, readonly) NSArray<TorrentFile *> *files;
@property (nonatomic, readonly) unsigned long long totalSize;

/* nil when the data is not a version 1 (or hybrid) torrent. */
+ (instancetype)metainfoWithData: (NSData *)data;

@end
