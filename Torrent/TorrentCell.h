/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@class TorrentItem;

/* One row of the torrent list, laid out like Transmission-Qt's delegates:
 * icon, name, progress text, progress bar and status line, or, in the compact
 * view, icon, name, short status and a small bar with the percentage. */
@interface TorrentCell : NSCell

@property (nonatomic, strong) TorrentItem *item;
@property (nonatomic, assign) BOOL compact;

+ (CGFloat)rowHeightCompact: (BOOL)compact;

@end
