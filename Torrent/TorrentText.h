/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

@class TorrentItem;

/* The texts under a torrent's name, word for word Transmission's. */
@interface TorrentText : NSObject

/* "10 MB of 20 MB (50%) - 3 minutes left" */
+ (NSString *)progressText: (TorrentItem *)item;

/* "Downloading from 2 of 5 connected peers - (down) 1 MB/s (up) 10 kB/s" */
+ (NSString *)statusText: (TorrentItem *)item;

/* The one line of the compact view. */
+ (NSString *)shortStatusText: (TorrentItem *)item;

/* "Downloading", "Queued for seeding", ... */
+ (NSString *)activityText: (TorrentItem *)item;

@end
