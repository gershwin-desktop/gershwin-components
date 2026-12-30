/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_DiskMounts.m - what is mounted of a disk, and how an assistant tells
 * the workspace it unmounts it, so the volumes do not count as removed
 * unexpectedly.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSDiskUtilities.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("partitions of a disk")
    PASS([GSDiskUtilities isDevice: @"/dev/sdb1" onDisk: @"sdb"], "sdb1 of sdb");
    PASS([GSDiskUtilities isDevice: @"sdb12" onDisk: @"sdb"], "sdb12 of sdb, without /dev");
    PASS([GSDiskUtilities isDevice: @"/dev/sdb" onDisk: @"sdb"], "the disk itself");
    PASS(![GSDiskUtilities isDevice: @"/dev/sda1" onDisk: @"sdb"], "never sda1 of sdb");
    PASS(![GSDiskUtilities isDevice: @"/dev/sdba1" onDisk: @"sdb"], "never sdba1 of sdb");
    PASS([GSDiskUtilities isDevice: @"/dev/nvme0n1p2" onDisk: @"nvme0n1"], "nvme0n1p2 of nvme0n1");
    PASS(![GSDiskUtilities isDevice: @"/dev/nvme0n10" onDisk: @"nvme0n1"], "never nvme0n10 of nvme0n1");
    PASS(![GSDiskUtilities isDevice: @"/dev/nvme0n10p1" onDisk: @"nvme0n1"], "nor its partitions");
    PASS([GSDiskUtilities isDevice: @"/dev/mmcblk0p1" onDisk: @"mmcblk0"], "mmcblk0p1 of mmcblk0");
    PASS([GSDiskUtilities isDevice: @"/dev/da0p1" onDisk: @"da0"], "da0p1 of da0");
    PASS([GSDiskUtilities isDevice: @"/dev/da0s1a" onDisk: @"da0"], "da0s1a of da0");
    PASS(![GSDiskUtilities isDevice: @"/dev/da01" onDisk: @"da0"], "never da01 of da0");
    PASS(![GSDiskUtilities isDevice: @"/dev/da10p1" onDisk: @"da1"], "never da10p1 of da1");
    PASS([GSDiskUtilities isDevice: @"/dev/sd0a" onDisk: @"sd0"], "sd0a of sd0");
    PASS(![GSDiskUtilities isDevice: @"/dev/sd0z" onDisk: @"sd0"], "no OpenBSD partition z");
    PASS(![GSDiskUtilities isDevice: @"tmpfs" onDisk: @"sdb"], "no file system without a device");
  END_SET("partitions of a disk")

  START_SET("the tool that unmounts")
    PASS([[NSFileManager defaultManager] isExecutableFileAtPath: GSUmountToolPath],
         "it is where this system has it: %s", [GSUmountToolPath UTF8String]);
  END_SET("the tool that unmounts")

  START_SET("the mount table")
    NSString *mounts =
      @"/dev/sda2 / ext4 rw,relatime 0 0\n"
      @"proc /proc proc rw 0 0\n"
      @"/dev/sdb1 /media/user/GERSHWIN\\040LIVE iso9660 ro 0 0\n"
      @"/dev/sdb2 /media/user/EFI vfat rw 0 0\n"
      @"/dev/sdb2 /media/user/EFI/inner vfat rw 0 0\n"
      @"/dev/sdc1 /media/user/Other ext4 rw 0 0\n";
    NSArray *table = [GSDiskUtilities mountTableFromProcMounts: mounts];
    PASS([table count] == 6, "every line is read");
    PASS_EQUAL(table[2], (@[ @"/dev/sdb1", @"/media/user/GERSHWIN LIVE" ]), "an escaped space is undone");
    NSArray *points = [GSDiskUtilities mountPointsOfDisk: @"sdb" inMountTable: table];
    PASS([points count] == 3 && [points containsObject: @"/media/user/GERSHWIN LIVE"]
         && [points indexOfObject: @"/media/user/EFI/inner"] < [points indexOfObject: @"/media/user/EFI"],
         "the disk's mount points, an inner one before the one it is in: %s",
         [[points description] UTF8String]);
    PASS_EQUAL([GSDiskUtilities mountPointsOfDisk: @"sdd" inMountTable: table], @[],
               "nothing of a disk that is not mounted");
    PASS([[GSDiskUtilities mountTable] count] > 0, "the system's table has entries");
  END_SET("the mount table")

  START_SET("telling the workspace")
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_DiskMounts-%d", (int)getpid()]];
    [GSDiskUtilities announceUnmountOfMountPoints: @[ @"/media/user/EFI", @"/media/user/GERSHWIN LIVE" ]
                                             file: file];
    PASS_EQUAL([NSString stringWithContentsOfFile: file encoding: NSUTF8StringEncoding error: NULL],
               @"/media/user/EFI\n/media/user/GERSHWIN LIVE\n",
               "the tools' file names each mount point on a line of its own");
    [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
    [GSDiskUtilities announceUnmountOfMountPoints: @[] file: file];
    PASS(![[NSFileManager defaultManager] fileExistsAtPath: file], "nothing to announce, no file");
  END_SET("telling the workspace")

  START_SET("unmounting")
    __block NSArray *asked = nil;
    BOOL clean = [GSDiskUtilities unmountPartitionsForDisk: @"gsnodisk9" using: ^BOOL(NSArray *mountPoints) {
      asked = mountPoints;
      return YES;
    }];
    PASS(clean && asked == nil, "a disk with nothing mounted needs no unmount");
    NSDate *start = [NSDate date];
    clean = [GSDiskUtilities unmountPartitionsAfterWritingDisk: @"gsnodisk9" quietPeriod: 0.5 limit: 5
                                                         using: ^BOOL(NSArray *mountPoints) {
      asked = mountPoints;
      return YES;
    }];
    NSTimeInterval waited = -[start timeIntervalSinceNow];
    PASS(clean && asked == nil && waited >= 0.5 && waited < 2,
         "after writing, it waits for the quiet period and no longer: %.2f s", waited);
  END_SET("unmounting")

  [arp release];
  return 0;
}
