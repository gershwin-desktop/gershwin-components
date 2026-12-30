/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMDiskUtility.h
// Create Live Media Assistant - Disk Utility
//

#import <Foundation/Foundation.h>

@interface CLMDisk : NSObject
@property (nonatomic, retain) NSString *deviceName;
@property (nonatomic, retain) NSString *description;
@property (nonatomic, assign) long long size;
@property (nonatomic, retain) NSString *geomName;
@property (nonatomic, assign) BOOL isRemovable;
@property (nonatomic, assign) BOOL isWritable;
@end

@interface CLMDiskUtility : NSObject

+ (NSArray *)getAvailableDisks;
+ (CLMDisk *)getDiskInfo:(NSString *)deviceName;
/* Unmounts what is mounted of the disk, telling the workspace first so it
   does not report the volumes as removed unexpectedly; YES when nothing of
   it is mounted any more. */
+ (BOOL)unmountPartitionsForDisk:(NSString *)deviceName;
/* The same after the disk was written, also for the partitions the system
   mounts once it reads them.  Blocks for a few seconds. */
+ (BOOL)unmountPartitionsAfterWritingDisk:(NSString *)deviceName;
+ (NSString *)formatSize:(long long)sizeInBytes;

@end
