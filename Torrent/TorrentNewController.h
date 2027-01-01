/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* New Torrent: makes a .torrent file from a file or folder. */
@interface TorrentNewController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

@end
