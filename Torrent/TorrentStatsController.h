/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* Transfer totals of this run and of all runs. */
@interface TorrentStatsController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

@end
