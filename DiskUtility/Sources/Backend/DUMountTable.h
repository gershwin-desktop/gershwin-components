/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class DUProcessResult;
@class DUStorageObject;

@interface DUMount : NSObject
@property (nonatomic, copy) NSString *source;
@property (nonatomic, copy) NSString *mountPoint;
@property (nonatomic, copy) NSString *filesystemType;
// The device nodes this mount keeps open. Not the source string: that may be
// a label or symlink, and FUSE may give none at all.
@property (nonatomic, copy) NSArray<NSString *> *devices;
@end

typedef NSArray<DUMount *> * (^DUMountReader)(NSError **error);
// Unmounts one entry the way the platform allows; the result of the tool run.
typedef DUProcessResult * (^DUUnmounter)(DUMount *mount);

// The one place that decides what has to be unmounted before a device is
// unmounted, ejected, checked, repaired or written, on every platform.
@interface DUMountTable : NSObject

// The kernel's table now, devices resolved; nil with an error when it cannot
// be read, which must never pass for "nothing is mounted".
+ (NSArray<DUMount *> *)currentMounts:(NSError **)error;

// The same table as {device node: {mountPoint, fstype}}, for discovery.
+ (NSDictionary<NSString *, NSDictionary *> *)currentTableByDevice;

+ (NSArray<NSString *> *)devicesForSource:(NSString *)source
                               mountPoint:(NSString *)mountPoint
                           filesystemType:(NSString *)filesystemType
                                  aliases:(NSDictionary<NSString *,
                                                        NSArray *> *)aliases
                             commandLines:(NSArray<NSString *> *)commandLines;

// The device nodes of the object and everything below it.
+ (NSArray<NSString *> *)nodesOfObject:(DUStorageObject *)object;

// Mounts of the nodes (a whole disk includes its partitions) and whatever is
// mounted inside them, in the order they have to be unmounted.
+ (NSArray<DUMount *> *)mountsOfNodes:(NSArray<NSString *> *)nodes
                              inTable:(NSArray<DUMount *> *)table;

// nil once the table shows nothing of the nodes mounted. Blocks.
+ (NSError *)unmountNodes:(NSArray<NSString *> *)nodes
                   reader:(DUMountReader)reader
                unmounter:(DUUnmounter)unmounter;

@end
