/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// GSDiskUtilities.h
// GSAssistantFramework - Disk Management Utilities
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/* Linux distributions have umount in /bin only; the BSDs in /sbin only. */
#ifdef __linux__
#define GSUmountToolPath @"/bin/umount"
#else
#define GSUmountToolPath @"/sbin/umount"
#endif

@interface GSDisk : NSObject
@property (nonatomic, strong) NSString *deviceName;
@property (nonatomic, strong) NSString *description;
@property (nonatomic, assign) long long size;
@property (nonatomic, strong) NSString *geomName;
@property (nonatomic, assign) BOOL isRemovable;
@property (nonatomic, assign) BOOL isWritable;
@end

@interface GSDiskUtilities : NSObject

+ (NSArray *)getAvailableDisks;
+ (nullable GSDisk *)getDiskInfo:(NSString *)deviceName;
/* Unmounts what is mounted of the disk with umount, as the user, telling
 * the workspace first (see below). */
+ (BOOL)unmountPartitionsForDisk:(NSString *)deviceName;
+ (NSString *)formatSize:(long long)sizeInBytes;
+ (NSString *)formatSizeWithUnit:(long long)sizeInBytes unit:(NSString *)preferredUnit;

/* Disk names in the form Disk Utility uses, so a disk reads the same in
 * every program: the size first, then what the disk is, for example
 * "256.0 GB Virtual Disk".  Sizes count in steps of 1024 like there. */
+ (NSString *)humanReadableSize:(unsigned long long)bytes;
// The model the disk reports, or its kind from the device node name
// ("vda", "nvme0n1", "mmcblk0", "da0") when it reports none.
+ (NSString *)productNameForDiskModel:(nullable NSString *)model
                             nodeName:(NSString *)nodeName
                            removable:(BOOL)removable;
+ (NSString *)displayNameForDiskWithSize:(nullable NSString *)sizeText
                             productName:(NSString *)productName;

/* What is mounted of a disk, and unmounting it so that the workspace does
 * not report the volumes as removed unexpectedly.  The workspace learns of
 * an unmount from a distributed notification for each mount point
 * (GWWorkspaceWillUnmountNotification, then GWWorkspaceDidUnmountNotification,
 * userInfo GWUnmountPath) and from the file the eject and umount tools
 * write, one mount point per line; both generations of the workspace read
 * one of them. */

/* The mount table: pairs of device path and mount point, device labels
 * resolved to the partition they name where the system has them. */
+ (NSArray *)mountTable;
/* The pairs in the text of /proc/self/mounts, with its octal escapes
 * ("\040" for a space) undone. */
+ (NSArray *)mountTableFromProcMounts:(NSString *)text;
/* YES when device ("/dev/sdb1" or "sdb1") is the disk itself or one of
 * its partitions: sdb1 of sdb, nvme0n1p2 of nvme0n1, da0p1 and da0s1a of
 * da0, sd0a of sd0, but never sdb1 of sda or nvme0n10 of nvme0n1. */
+ (BOOL)isDevice:(NSString *)device onDisk:(NSString *)diskName;
/* The mount points of the disk and its partitions in table. */
+ (NSArray *)mountPointsOfDisk:(NSString *)diskName inMountTable:(NSArray *)table;
/* Announces and reports unmounts to the workspace; announcing writes file
 * too (nil for the tools' file). */
+ (void)announceUnmountOfMountPoints:(NSArray *)mountPoints file:(nullable NSString *)file;
+ (void)reportUnmountOfMountPoints:(NSArray *)mountPoints;
/* Unmounts what is mounted of the disk with unmount (given the mount
 * points, YES when it ran), announced and reported; YES when nothing of
 * the disk is mounted afterwards. */
+ (BOOL)unmountPartitionsForDisk:(NSString *)diskName
                           using:(BOOL (^)(NSArray *mountPoints))unmount;
/* After a disk was written, the system reads its new partitions and may
 * mount them: unmounts whatever of it gets mounted until nothing more was
 * mounted for quietPeriod, at most for limit seconds.  Blocks; YES when
 * nothing of the disk is mounted at the end. */
+ (BOOL)unmountPartitionsAfterWritingDisk:(NSString *)diskName
                              quietPeriod:(NSTimeInterval)quietPeriod
                                    limit:(NSTimeInterval)limit
                                    using:(BOOL (^)(NSArray *mountPoints))unmount;

// Convenience methods
+ (NSArray *)getRemovableDisks;
+ (NSArray *)getDisksWithMinimumSize:(long long)minimumBytes;

@end

NS_ASSUME_NONNULL_END
