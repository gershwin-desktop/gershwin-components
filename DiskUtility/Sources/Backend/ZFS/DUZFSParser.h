/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

#import "DUZFSPool.h"
#import "DUZFSVolume.h"

// Reads what zpool(8) and zfs(8) print. Pure: no processes, no disk access.
// Tools run with LC_ALL=C.
@interface DUZFSParser : NSObject
// The -o lists the parsers below expect.
+ (NSString *)poolListColumns;      // zpool list -H -p -o
+ (NSString *)datasetListColumns;   // zfs list -H -p -t filesystem,volume -o
+ (NSString *)snapshotListColumns;  // zfs list -H -p -d 1 -t snapshot -s createtxg -o

// zpool list; pools without disks, scan or volumes yet.
+ (NSArray<DUZFSPool *> *)poolsFromList:(NSString *)output;
// zpool status -P -L -p -v for one or more pools: fills disks, scan,
// statusText, health and damagedFiles of the pools of the same name.
+ (void)applyStatus:(NSString *)output toPools:(NSArray<DUZFSPool *> *)pools;
// zfs list, as volumes in input order, no hierarchy. Every dataset, the
// pure grouping ones too (see -volumeTree...).
+ (NSArray<DUZFSVolume *> *)volumesFromList:(NSString *)output;
// Puts the volumes below their pools and sets pool sizes from each pool's
// root dataset. A dataset that only groups others (canmount=off, or
// mountpoint none/legacy and not mounted, with children) is left out and
// its children move up. Two siblings of the same name get their path.
+ (void)attachVolumes:(NSArray<DUZFSVolume *> *)volumes
              toPools:(NSArray<DUZFSPool *> *)pools;
+ (NSArray<DUZFSSnapshot *> *)snapshotsFromList:(NSString *)output;
// `zpool import` without a pool name: pools that could be put into use.
+ (NSArray<DUZFSPool *> *)importablePoolsFromList:(NSString *)output;
// `zdb -l <device>`: @{ @"name", @"guid" } or nil when it has no label.
+ (NSDictionary<NSString *, NSString *> *)labelFromZdb:(NSString *)output;
@end
