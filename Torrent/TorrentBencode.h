/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

/* The encoding of .torrent files (BEP 3). Dictionaries come back as
 * NSDictionary with string keys, byte strings as NSData, integers as NSNumber
 * and lists as NSArray. */
@interface TorrentBencode : NSObject

/* nil when the data is not exactly one well-formed value. */
+ (id)objectFromData: (NSData *)data;

@end
