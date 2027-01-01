/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* New Torrent: makes a .torrent file from a file or folder. */
@interface TorrentNewController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

@end
