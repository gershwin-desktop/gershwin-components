/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>

/* Makes a .torrent file from a file or folder, with libtransmission's
 * builder. The header stays Objective-C. */
@interface TorrentMaker : NSObject

- (instancetype)initWithSource: (NSString *)path;

@property (nonatomic, readonly) NSUInteger fileCount;
@property (nonatomic, readonly) unsigned long long totalSize;
@property (nonatomic, readonly) unsigned long long pieceCount;
/* Bytes, a power of two. */
@property (nonatomic, assign) unsigned long long pieceSize;

/* Announce addresses, one per line; a blank line starts another tier. */
@property (nonatomic, copy) NSString *trackers;
@property (nonatomic, copy) NSString *comment;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, assign) BOOL isPrivate;

/* Hashes all data on another thread; progress (0 to 1) can be read meanwhile.
 * The completion arrives on the main thread, nil meaning success. */
- (void)writeToFile: (NSString *)path completion: (void (^)(NSString *errorText))completion;
- (double)progress;
- (void)cancel;

@end
