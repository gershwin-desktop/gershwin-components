/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The assistant asks before writing an image made for another processor. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMArchitecture.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL(CLMArchitectureOfImageName(@"gershwin-on-debian-dev-20261222140834-x86_64.iso"),
             @"x86_64", "x86_64 image");
  PASS_EQUAL(CLMArchitectureOfImageName(@"gershwin-on-nextbsd-rc-1-aarch64-rpi.img.xz"),
             @"aarch64", "Raspberry Pi image");
  PASS_EQUAL(CLMArchitectureOfImageName(@"debian-13-amd64.iso"), @"x86_64",
             "amd64 is x86_64");
  PASS_EQUAL(CLMArchitectureOfImageName(@"FreeBSD-14-arm64.img"), @"aarch64",
             "arm64 is aarch64");
  PASS_EQUAL(CLMArchitectureOfImageName(@"old-i686.iso"), @"i386", "i686 is i386");
  PASS(CLMArchitectureOfImageName(@"ventoy-1.1.19-livecd.iso") == nil,
       "a name without an architecture says nothing");
  PASS(CLMArchitectureOfImageName(@"charm64bit.iso") == nil,
       "only whole words count");

  PASS_EQUAL(CLMNormalizedArchitecture(@"arm64"), @"aarch64",
             "BSD machine name arm64");
  PASS_EQUAL(CLMNormalizedArchitecture(@"amd64"), @"x86_64",
             "BSD machine name amd64");
  PASS_EQUAL(CLMNormalizedArchitecture(@"armv7l"), @"arm", "32-bit ARM");
  PASS([CLMMachineArchitecture() length] > 0, "this machine has one");
  [arp release];
  return 0;
}
