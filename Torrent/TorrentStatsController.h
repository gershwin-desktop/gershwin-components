/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* Transfer totals of this run and of all runs. */
@interface TorrentStatsController : NSWindowController

- (instancetype)initWithSession: (id<TorrentSession>)session;

@end
