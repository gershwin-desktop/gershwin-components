/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "TorrentDetails.h"

/* A folder or file of a torrent, for the file trees. A folder sums up its
 * children; its wanted state and priority are mixed when they differ. */
@interface TorrentFileNode : NSObject

@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSArray<TorrentFileNode *> *children;
@property (nonatomic, readonly) BOOL isFolder;
@property (nonatomic, readonly) unsigned long long length;
@property (nonatomic, readonly) unsigned long long have;

/* NSOnState, NSOffState or NSMixedState. */
@property (nonatomic, readonly) NSInteger wantedState;

/* NSNotFound when the files below differ. */
@property (nonatomic, readonly) NSInteger priority;

/* The file indexes at and below this node. */
@property (nonatomic, readonly) NSIndexSet *fileIndexes;

/* The root holds the top entries; it is not shown itself. */
+ (TorrentFileNode *)treeWithFiles: (NSArray<TorrentFile *> *)files;

- (void)setWanted: (BOOL)wanted;
- (void)setPriorityValue: (TorrentPriority)priority;

/* Takes the sizes and states of a newer snapshot of the same files, keeping
 * the nodes (and with them what is expanded and selected). */
- (void)updateWithFiles: (NSArray<TorrentFile *> *)files;

- (void)collectUnwanted: (NSMutableIndexSet *)unwanted
                   high: (NSMutableIndexSet *)high
                    low: (NSMutableIndexSet *)low;

@end
