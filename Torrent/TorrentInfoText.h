/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

@class TorrentDetails;
@class TorrentTracker;

/* The texts of the properties window, worded as Transmission-Qt's, for one or
 * several torrents. */
@interface TorrentInfoText : NSObject

/* Keys: have, availability, uploaded, downloaded, state, running, remaining,
 * activity, error, size, location, hash, privacy, origin, added, comment,
 * labels. */
+ (NSDictionary<NSString *, NSString *> *)valuesForDetails: (NSArray<TorrentDetails *> *)torrents
                                                       now: (NSTimeInterval)now;

/* The lines below a tracker's name; with more also the scrape. */
+ (NSString *)trackerText: (TorrentTracker *)tracker showMore: (BOOL)more now: (NSTimeInterval)now;

@end
