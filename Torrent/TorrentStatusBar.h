/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@protocol TorrentSession;

/* The line below the list: the options menu with the quick limits, the
 * temporary speed limit switch, the transfer speeds and the ratio or transfer
 * totals with their menu. */
@interface TorrentStatusBar : NSView

- (instancetype)initWithFrame: (NSRect)frame session: (id<TorrentSession>)session;

/* Speeds in kB/s, and whether anything is being sent or received. */
- (void)showDownload: (double)down upload: (double)up sending: (BOOL)sending receiving: (BOOL)receiving;

/* Reads the limits and totals again. */
- (void)refreshTotals;

@end
