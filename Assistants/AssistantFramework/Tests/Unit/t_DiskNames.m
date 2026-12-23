/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_DiskNames.m - assistants name disks the way Disk Utility does: size
 * first, then the model or, without one, the kind of disk.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSTestLanguage.h"
#import "GSDiskUtilities.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  GSTestUseEnglish();

  START_SET("sizes")
    PASS_EQUAL([GSDiskUtilities humanReadableSize: 274877906944ULL], @"256.0 GB",
               "256 GiB reads 256.0 GB, as in Disk Utility");
    PASS_EQUAL([GSDiskUtilities humanReadableSize: 10695475ULL], @"10.2 MB",
               "megabytes keep one decimal");
    PASS_EQUAL([GSDiskUtilities humanReadableSize: 512ULL], @"512 B",
               "bytes have no decimals");
  END_SET("sizes")

  START_SET("kinds")
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: @"" nodeName: @"vda" removable: NO],
               @"Virtual Disk", "a paravirtual disk without a model");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: nil nodeName: @"vtbd0" removable: NO],
               @"Virtual Disk", "also on FreeBSD");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: @"  " nodeName: @"nvme0n1" removable: NO],
               @"NVMe Disk", "a blank model counts as none");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: nil nodeName: @"mmcblk0" removable: NO],
               @"SD Card", "a memory card");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: nil nodeName: @"sdb" removable: YES],
               @"External Disk", "a removable disk");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: nil nodeName: @"sda" removable: NO],
               @"Disk", "anything else");
    PASS_EQUAL([GSDiskUtilities productNameForDiskModel: @"Samsung SSD 860 " nodeName: @"sda" removable: NO],
               @"Samsung SSD 860", "the reported model wins");
  END_SET("kinds")

  START_SET("names")
    PASS_EQUAL([GSDiskUtilities displayNameForDiskWithSize: @"256.0 GB" productName: @"Virtual Disk"],
               @"256.0 GB Virtual Disk", "size first, then the disk");
    PASS_EQUAL([GSDiskUtilities displayNameForDiskWithSize: nil productName: @"Disk"],
               @"Disk", "without a size the name stands alone");
  END_SET("names")

  [arp release];
  return 0;
}
