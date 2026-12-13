/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What About This Computer reads: os-release of several systems, the
   processor from /proc/cpuinfo and from a device tree, the display server
   and the memory.  Only text is read, so no machine of each kind is
   needed; the last set runs the whole reading on this machine. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AboutComputerInfo.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *os;

  START_SET("the operating system")
  os = AboutParseOSRelease(@"PRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\n"
                           @"NAME=\"Debian GNU/Linux\"\nVERSION_ID=\"13\"\n"
                           @"HOME_URL=\"https://www.debian.org/\"\n");
  PASS_EQUAL([os objectForKey: @"HOME_URL"], @"https://www.debian.org/",
             "a value keeps its own = and loses its quotes");
  PASS_EQUAL(AboutOSDescription(os, @"Linux"), @"Debian GNU/Linux 13",
             "name and version id");
  os = AboutParseOSRelease(@"NAME=FreeBSD\nVERSION=15.0-RELEASE\nVERSION_ID=15.0\n");
  PASS_EQUAL(AboutOSDescription(os, @"FreeBSD"), @"FreeBSD 15.0", "FreeBSD");
  os = AboutParseOSRelease(@"NAME=\"Arch Linux\"\nPRETTY_NAME=\"Arch Linux\"\nBUILD_ID=rolling\n");
  PASS_EQUAL(AboutOSDescription(os, @"Linux"), @"Arch Linux",
             "a rolling release without a version is named alone");
  PASS_EQUAL(AboutOSDescription(AboutParseOSRelease(nil), @"OpenBSD"), @"OpenBSD",
             "without os-release the kernel's name is the system's");
  PASS_EQUAL(AboutOSDescription(AboutParseOSRelease(@"# comment\n"), nil), @"Unknown",
             "nothing known says so");
  END_SET("the operating system")

  START_SET("the processor")
  PASS_EQUAL(AboutCPUInfoModelName(
               @"processor\t: 0\nvendor_id\t: GenuineIntel\n"
               @"model name\t: Intel(R) Core(TM) i7-1185G7 @ 3.00GHz\n"
               @"processor\t: 1\nmodel name\t: Intel(R) Core(TM) i7-1185G7 @ 3.00GHz\n"),
             @"Intel(R) Core(TM) i7-1185G7 @ 3.00GHz", "the x86 model name");
  PASS(AboutCPUInfoModelName(@"processor\t: 0\nBogoMIPS\t: 108.00\n") == nil,
       "an ARM cpuinfo has no model name");
  PASS_EQUAL(AboutProcessorFromCompatible(
               @"raspberrypi,5-model-b\0brcm,bcm2712\0"),
             @"Broadcom BCM2712", "a Raspberry Pi 5 is a Broadcom BCM2712");
  PASS_EQUAL(AboutProcessorFromCompatible(@"radxa,rock-5b rockchip,rk3588"),
             @"Rockchip RK3588", "a Rock 5B is a Rockchip RK3588");
  PASS(AboutProcessorFromCompatible(@"acme,board") == nil,
       "an unknown chip maker names nothing");
  PASS(AboutProcessorFromCompatible(nil) == nil, "no device tree names nothing");
  END_SET("the processor")

  START_SET("the virtual machine")
  PASS_EQUAL(AboutHypervisorName(@"KVMKVMKVM"), @"KVM",
             "KVM (and Firecracker on it) signs as KVMKVMKVM");
  PASS_EQUAL(AboutHypervisorName(@"Microsoft Hv"), @"Hyper-V", "Hyper-V");
  PASS_EQUAL(AboutHypervisorName(@"VBoxVBoxVBox"), @"VirtualBox", "VirtualBox");
  PASS_EQUAL(AboutHypervisorName(@"bhyve bhyve "), @"bhyve",
             "a signature padded with spaces");
  PASS(AboutHypervisorName(@"NoSuchHyperV") == nil, "an unknown hypervisor names nothing");
  PASS(AboutHypervisorName(@"") == nil, "no signature names nothing");
  END_SET("the virtual machine")

  START_SET("the serial number")
  PASS_EQUAL(AboutCPUInfoSerial(@"processor\t: 0\nHardware\t: BCM2835\n"
                                @"Serial\t\t: 10000000a1b2c3d4\nModel\t\t: Raspberry Pi 4\n"),
             @"10000000a1b2c3d4", "a Raspberry Pi's serial in cpuinfo");
  PASS(AboutCPUInfoSerial(@"processor\t: 0\nmodel name\t: Intel\n") == nil,
       "an x86 cpuinfo has no serial");
  PASS_EQUAL(AboutUsableSerial(@"PF2ABCDE\n"), @"PF2ABCDE", "a real serial number");
  PASS_EQUAL(AboutUsableSerial(@"To Be Filled By O.E.M.\n"), @"To Be Filled By O.E.M.",
             "a board maker's placeholder is shown as it is");
  PASS_EQUAL(AboutUsableSerial(@"0000000000000000"), @"0000000000000000",
             "all zeros are shown as they are");
  PASS(AboutUsableSerial(@"") == nil, "nothing");
  END_SET("the serial number")

  START_SET("the running machine")
  NSDictionary *info = AboutComputerCurrentInfo();
  NSArray *keys = @[AboutManufacturerKey, AboutModelKey, AboutModelNumberKey,
                    AboutProcessorKey, AboutMemoryKey, AboutOSKey, AboutKernelKey,
                    AboutStartupDiskKey];
  for (NSString *key in keys) {
    PASS([info[key] length] > 0, "%s is never empty", [key UTF8String]);
  }
  END_SET("the running machine")

  START_SET("the display server and the memory")
  PASS_EQUAL(AboutDisplayServerName(@"The X.Org Foundation", 12101004),
             @"X.Org 12101004", "X.Org");
  PASS_EQUAL(AboutDisplayServerName(@"XLibre", 250000), @"XLibre 250000", "XLibre");
  PASS_EQUAL(AboutDisplayServerName(@"Acme X", 3), @"Acme X 3",
             "another server is named as it calls itself");
  PASS_EQUAL(AboutMemoryDescription(16ULL * 1024 * 1024 * 1024), @"16384 MB", "16 GB");
  PASS(AboutMemoryDescription(0) == nil, "an unknown size is not 0 MB");
  PASS_EQUAL(AboutDiskSizeDescription(512110190592ULL), @"512 GB", "a 512 GB disk");
  PASS_EQUAL(AboutDiskSizeDescription(9800000000ULL), @"9.8 GB", "small sizes keep a decimal");
  PASS_EQUAL(AboutDiskSizeDescription(2000398934016ULL), @"2.0 TB", "a 2 TB disk");
  PASS(AboutDiskSizeDescription(0) == nil, "an unknown disk size is not 0 GB");
  PASS_EQUAL(AboutDiskDescription(64000000000ULL, 41000000000ULL),
             @"41 GB available of 64 GB", "what is left of the disk");
  PASS_EQUAL(AboutDiskDescription(64000000000ULL, 0), @"0 GB available of 64 GB",
             "a full disk");
  PASS(AboutDiskDescription(0, 0) == nil, "no disk size says nothing");
  END_SET("the display server and the memory")

  START_SET("this machine")
  NSDictionary *info = AboutComputerCurrentInfo();
  NSArray *keys = [NSArray arrayWithObjects: AboutManufacturerKey, AboutModelKey,
    AboutModelNumberKey, AboutProcessorKey, AboutMemoryKey, AboutOSKey,
    AboutKernelKey, AboutDisplayServerKey, nil];
  BOOL all = YES;
  for (NSString *key in keys)
    {
      all = all && [[info objectForKey: key] isKindOfClass: [NSString class]];
    }
  PASS(all, "every row has text");
  PASS([[info objectForKey: AboutMemoryKey] hasSuffix: @" MB"],
       "the memory is known (%s)", [[info objectForKey: AboutMemoryKey] UTF8String]);
  PASS(![[info objectForKey: AboutKernelKey] isEqual: @"Unknown"],
       "the kernel is known (%s)", [[info objectForKey: AboutKernelKey] UTF8String]);
  END_SET("this machine")

  [arp release];
  return 0;
}
