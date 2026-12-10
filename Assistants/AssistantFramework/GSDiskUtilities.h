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

// Convenience methods
+ (NSArray *)getRemovableDisks;
+ (NSArray *)getDisksWithMinimumSize:(long long)minimumBytes;

@end

NS_ASSUME_NONNULL_END
