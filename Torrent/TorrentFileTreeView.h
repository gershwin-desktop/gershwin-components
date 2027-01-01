/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>
#import "TorrentDetails.h"

/* The files of a torrent as a tree with sizes, progress, a download switch and
 * a priority for each file or folder. */
@interface TorrentFileTreeView : NSScrollView

/* showProgress adds the column of what is there already. */
- (instancetype)initWithFrame: (NSRect)frame showProgress: (BOOL)showProgress;

/* The same files in a newer state keep what is expanded. */
- (void)setFiles: (NSArray<TorrentFile *> *)files;

- (void)collectUnwanted: (NSMutableIndexSet *)unwanted
                   high: (NSMutableIndexSet *)high
                    low: (NSMutableIndexSet *)low;

@property (nonatomic, copy) void (^wantedChanged)(NSIndexSet *files, BOOL wanted);
@property (nonatomic, copy) void (^priorityChanged)(NSIndexSet *files, TorrentPriority priority);
/* Names are editable only when set. */
@property (nonatomic, copy) void (^renamed)(NSString *path, NSString *name);

@end
