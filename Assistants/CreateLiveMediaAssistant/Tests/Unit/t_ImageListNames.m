/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The image list leaves out what all file names share. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMImageListNames.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL(CLMImageListNames(([NSArray arrayWithObjects:
               @"gershwin-on-debian-rc-1-x86_64.iso",
               @"gershwin-on-nextbsd-dev-2-aarch64-rpi.img.xz", nil])),
             ([NSArray arrayWithObjects:@"debian-rc-1-x86_64.iso",
               @"nextbsd-dev-2-aarch64-rpi.img.xz", nil]),
             "a shared beginning goes");
  PASS_EQUAL(CLMImageListNames(([NSArray arrayWithObjects:
               @"ventoy-1.1.19-livecd.iso", @"ventoy-1.1.18-livecd.iso", nil])),
             ([NSArray arrayWithObjects:@"1.1.19", @"1.1.18", nil]),
             "shared beginning and end go");
  PASS_EQUAL(CLMImageListNames(([NSArray arrayWithObjects:
               @"os-debian.iso", @"os-devuan.iso", nil])),
             ([NSArray arrayWithObjects:@"debian", @"devuan", nil]),
             "only whole parts go, not shared letters");
  PASS_EQUAL(CLMImageListNames([NSArray arrayWithObject:@"a-b.iso"]),
             [NSArray arrayWithObject:@"a-b.iso"],
             "a single name stays as it is");
  PASS_EQUAL(CLMImageListNames(([NSArray arrayWithObjects:@"a.iso", @"a.iso", nil])),
             ([NSArray arrayWithObjects:@"a.iso", @"a.iso", nil]),
             "equal names are not emptied");
  PASS_EQUAL(CLMImageListNames(([NSArray arrayWithObjects:@"os.iso", @"os-lite.iso", nil])),
             ([NSArray arrayWithObjects:@"os", @"os-lite", nil]),
             "a name keeps at least its first part");
  [arp release];
  return 0;
}
