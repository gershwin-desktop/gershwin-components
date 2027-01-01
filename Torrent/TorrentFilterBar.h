/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@class TorrentFilter;
@class TorrentItem;

/* "Show:" with the activity and tracker lists, each entry with its count, and
 * the search field. */
@interface TorrentFilterBar : NSView

- (instancetype)initWithFrame: (NSRect)frame filter: (TorrentFilter *)filter;

/* Called when the user narrows or widens the list. */
@property (nonatomic, copy) void (^changed)(void);

- (void)updateCounts: (NSArray<TorrentItem *> *)items;

/* Shows every torrent again. */
- (void)clear;

@end
