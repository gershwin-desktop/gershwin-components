/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// CLMDiskUtility.m
// Create Live Media Assistant - Disk Utility
//

#import "CLMDiskUtility.h"
#import <GSDiskUtilities.h>

@implementation CLMDisk

@synthesize deviceName, description, size, geomName, isRemovable, isWritable;

@end

@implementation CLMDiskUtility

+ (NSArray *)getAvailableDisks
{
    NSDebugLLog(@"gwcomp", @"CLMDiskUtility: delegating to GSDiskUtilities");
    return [GSDiskUtilities getAvailableDisks];
}

+ (CLMDisk *)getDiskInfo:(NSString *)deviceName
{
    NSDebugLLog(@"gwcomp", @"CLMDiskUtility: delegating to GSDiskUtilities");
    GSDisk *gsDisk = [GSDiskUtilities getDiskInfo:deviceName];
    if (!gsDisk) return nil;

    CLMDisk *disk = [[CLMDisk alloc] init];
    disk.deviceName = gsDisk.deviceName;
    disk.description = gsDisk.description;
    disk.size = gsDisk.size;
    disk.geomName = gsDisk.geomName;
    disk.isRemovable = gsDisk.isRemovable;
    disk.isWritable = gsDisk.isWritable;
    return disk;
}

/* Unmounts as root, through the helper in the bundle. */
+ (BOOL (^)(NSArray *))helperUnmount
{
    return ^BOOL(NSArray *mountPoints) {
        NSString *helperPath = [[NSBundle mainBundle] pathForResource:@"clm-helper" ofType:nil];
        if (!helperPath) {
            NSLog(@"CLMDiskUtility: clm-helper not found in bundle");
            return NO;
        }
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:@"/usr/bin/sudo"];
        [task setArguments:[@[@"-A", @"-E", helperPath, @"unmount"] arrayByAddingObjectsFromArray:mountPoints]];
        @try {
            [task launch];
            [task waitUntilExit];
            return [task terminationStatus] == 0;
        } @catch (NSException *exception) {
            NSLog(@"CLMDiskUtility: Failed to run clm-helper unmount: %@", [exception reason]);
            return NO;
        }
    };
}

+ (BOOL)unmountPartitionsForDisk:(NSString *)deviceName
{
    return [GSDiskUtilities unmountPartitionsForDisk:deviceName using:[self helperUnmount]];
}

+ (BOOL)unmountPartitionsAfterWritingDisk:(NSString *)deviceName
{
    /* An automounter mounts the new partitions within a second or two of
       the kernel reading them; four quiet seconds mean none is coming. */
    return [GSDiskUtilities unmountPartitionsAfterWritingDisk:deviceName
                                                  quietPeriod:4.0
                                                        limit:20.0
                                                        using:[self helperUnmount]];
}

+ (NSString *)formatSize:(long long)sizeInBytes
{
    return [GSDiskUtilities formatSize:sizeInBytes];
}

@end
