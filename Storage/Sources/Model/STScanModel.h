/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The scan as the window sees it: objects for the few items on screen,
 * made on request from the scanner's compact tree, which stays the only
 * copy of everything else.  Every method takes the scanner's lock itself,
 * so the window can ask while the scan is still running.
 */

#import <Foundation/Foundation.h>
#include "STScan.h"
#include "STKind.h"
#include "STTreemap.h"

/// One file or folder, as shown in a list.
@interface STItem : NSObject
@property (nonatomic, readonly) uint32_t node;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) uint64_t size;      // on disk
@property (nonatomic, readonly) uint64_t length;    // apparent
@property (nonatomic, readonly) uint32_t items;
@property (nonatomic, readonly) NSDate *modified;
@property (nonatomic, readonly) BOOL isFolder;
@property (nonatomic, readonly) BOOL isUnreadable;
@property (nonatomic, readonly) st_kind kind;
/// The Trash folder, shown as one item named Trash.
@property (nonatomic, readonly) BOOL isTrash;
/// For lists of files from many folders: the folder it is in.
@property (nonatomic, copy) NSString *folder;
@end

typedef NS_ENUM(NSInteger, STScanState) {
    STScanRunning = ST_STATE_RUNNING,
    STScanDone = ST_STATE_DONE,
    STScanStopped = ST_STATE_CANCELLED,
    STScanFailed = ST_STATE_FAILED
};

@interface STScanModel : NSObject

/// Starts reading the folder at the given path.
- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) STScanState state;
/// errno of a failed start.
@property (nonatomic, readonly) int error;
/// Bumped whenever the tree changes, so views know to redraw.
@property (nonatomic, readonly) NSUInteger generation;

- (void)stop;

/// Whether the item is the Trash or in it, so already on its way out.
- (BOOL)isNodeInTrash:(uint32_t)node;

/// Total size found so far, and how many items.
- (uint64_t)totalSize;
- (uint32_t)totalItems;
- (uint64_t)problems;

/// The folder a scan thread read last, for "Reading ...".
- (NSString *)currentFolderPath;

- (STItem *)itemForNode:(uint32_t)node;
/// Largest first.
- (NSArray *)childrenOfNode:(uint32_t)node;
/// From the root down to and with node.
- (NSArray *)ancestorsOfNode:(uint32_t)node;
- (BOOL)isNode:(uint32_t)node below:(uint32_t)ancestor;

/// The path's raw bytes (names need not be UTF-8), and a string for
/// display.
- (NSData *)pathBytesOfNode:(uint32_t)node;
- (NSString *)displayPathOfNode:(uint32_t)node;
/// The path relative to the scanned folder, for display.
- (NSString *)relativePathOfNode:(uint32_t)node;

- (NSArray *)largestFilesBelow:(uint32_t)node count:(NSUInteger)count;
/// Bytes per kind below node; "totals" holds ST_KIND_COUNT entries.
- (void)kindTotalsBelow:(uint32_t)node into:(uint64_t *)totals;

/// Takes a node out after it went to the trash; YES when it was in.
- (BOOL)removeNode:(uint32_t)node;

/// The space moving the item to the Trash and emptying it would free:
/// nothing for a file that other places still use (hard links), and for
/// a folder its size less such files.
- (uint64_t)bytesFreedByRemovingNode:(uint32_t)node;

/// Lays out a folder's treemap, under the lock.
- (BOOL)buildTiles:(st_tiles *)tiles folder:(uint32_t)node bounds:(st_rect)bounds minArea:(double)minArea;

@end
