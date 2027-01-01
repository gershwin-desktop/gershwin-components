/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* Torrent Properties: Information, Peers, Tracker, Files and Options of one or
 * several torrents. */
@interface TorrentPropertiesController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

- (void)showTorrents: (NSArray<NSNumber *> *)ids;

/* Reads the torrents again. */
- (void)refresh;

@end
