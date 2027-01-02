/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "IAISORoute.h"

static NSString *Engine(void)
{
  return [[[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../.."] stringByStandardizingPath]
    stringByAppendingPathComponent: @"Resources/installer-ISO.sh"];
}

/* Runs shell code with the engine sourced, so stubs can replace the
 * system's own commands.  Returns the output; *status the exit status. */
static NSString *Run(NSString *code, int *status)
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *pipe = [NSPipe pipe];
  NSString *script = [NSString stringWithFormat:
    @"IA_ISO_LIB=1; . '%@'; %@", Engine(), code];

  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [NSArray arrayWithObjects: @"-c", script, nil]];
  [task setStandardOutput: pipe];
  [task setStandardError: pipe];
  [task launch];
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  *status = [task terminationStatus];
  NSString *out = [[[NSString alloc] initWithData: data
    encoding: NSUTF8StringEncoding] autorelease];
  [task release];
  return [out stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  int status = 0;

  START_SET("what the window makes of the engine's answer")
  IAISORoute *r = [IAISORoute routeFromCheckOutput:
    @"ISO_ROUTE:available\nFILE_SYSTEMS:ufs zfs fat32\n"];
  PASS([r state] == IAISORouteAvailable, "available");
  PASS_EQUAL([r fileSystems], ([NSArray arrayWithObjects:
    @"ufs", @"zfs", @"fat32", nil]), "file systems in the engine's order");
  PASS([[IAISORoute routeFromCheckOutput: @"ISO_ROUTE:not-live\n"] state]
    == IAISORouteNotLive, "not running live");
  PASS([[IAISORoute routeFromCheckOutput: @"ISO_ROUTE:bios\n"] state]
    == IAISORouteBIOS, "started by BIOS");
  PASS([[IAISORoute routeFromCheckOutput: @"ISO_ROUTE:unsupported\n"] state]
    == IAISORouteUnsupported, "unsupported");
  PASS([[IAISORoute routeFromCheckOutput: @"garbage"] state]
    == IAISORouteUnsupported, "no answer is not an offer");
  PASS([[IAISORoute routeFromCheckOutput: @"ISO_ROUTE:available\n"] state]
    == IAISORouteUnsupported, "no file system is not an offer");
  END_SET("what the window makes of the engine's answer")

  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:
    [dir stringByAppendingPathComponent: @"boot/lua"]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  for (NSString *sub in [NSArray arrayWithObjects:
    @"boot/defaults", @"boot/fonts", @"boot/images", nil])
    {
      [[NSFileManager defaultManager] createDirectoryAtPath:
        [dir stringByAppendingPathComponent: sub]
        withIntermediateDirectories: YES attributes: nil error: NULL];
    }
  [@"x" writeToFile: [dir stringByAppendingPathComponent: @"boot/loader.efi"]
    atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [@"'/boot/isoboot.default' file:match(\"^/Library/\")" writeToFile:
    [dir stringByAppendingPathComponent: @"boot/lua/iso.lua"]
    atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [@"" writeToFile: [dir stringByAppendingPathComponent: @"nextbsd-version"]
    atomically: NO encoding: NSUTF8StringEncoding error: NULL];

  /* A NextBSD live system started by UEFI, on a USB stick da0. */
  NSString *live = [NSString stringWithFormat:
    @"BOOT_DIR='%@/boot'; NEXTBSD_VERSION='%@/nextbsd-version';"
    @"uname() { echo amd64; };"
    @"sysctl() { echo UEFI; };"
    @"mount() { printf '/dev/md0\\t/\\tufs\\tro\\t1 1\\n/cow\\t/\\tunionfs\\trw\\t0 0\\n'; };"
    @"glabel() { echo 'iso9660/GERSHWIN  N/A  da0'; };", dir, dir];

  START_SET("when the route is offered")
  PASS_EQUAL(Run([live stringByAppendingString: @"route_state"], &status),
    @"available", "live NextBSD");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"glabel() { :; }; route_state"], &status), @"not-live",
    "no live medium");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"mount() { printf '/dev/da1p2\\t/\\tufs\\trw\\t1 1\\n'; }; route_state"],
    &status), @"not-live", "installed system with the stick plugged in");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"sysctl() { echo BIOS; }; route_state"], &status), @"bios", "BIOS");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"uname() { echo arm64; }; route_state"], &status), @"unsupported",
    "only x86_64 for now");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"BOOT_DIR=/nonexistent; route_state"], &status), @"available",
    "the system's own loader need not start ISO files");
  PASS_EQUAL(Run([live stringByAppendingString:
    @"NEXTBSD_VERSION=/nonexistent; route_state"], &status), @"unsupported",
    "not NextBSD");
  END_SET("when the route is offered")

  START_SET("where the loader comes from")
  NSString *loader = [NSString stringWithFormat:
    @"cd '%@'; mkdir -p dl1 dl2 old/lua;"
    @"LOADER_DIRS=\"$PWD/old $PWD/boot\"; get() { get_loader \"$PWD/$1\";"
    @" echo \"${LOADER_FROM#$PWD/}\"; };", dir];

  PASS_EQUAL(Run([loader stringByAppendingString:
    @"tar -czf new.tgz boot; fetch() { cp new.tgz dl1/loader.tgz; }; get dl1"],
    &status), @"dl1/boot", "the newest one, downloaded");
  PASS_EQUAL(Run([loader stringByAppendingString:
    @"fetch() { return 1; }; get dl2"], &status), @"boot",
    "without a network, the first of this computer that starts ISO files");
  PASS_EQUAL(Run([loader stringByAppendingString:
    @"fetch() { echo garbage > dl2/loader.tgz; };"
    @"tar() { command tar \"$@\" 2>/dev/null; }; get dl2"], &status), @"boot",
    "a download that is not an archive is not used");
  Run([loader stringByAppendingString:
    @"fetch() { return 1; }; LOADER_DIRS=$PWD/old; get dl2"], &status);
  PASS(status != 0, "none at all: fails");
  END_SET("where the loader comes from")

  START_SET("the image on the live medium")
  /* 64 KiB like the start of an ISO: the size of its volume at sector 16,
   * and a GPT header whose backup is the last sector of the image. */
  NSMutableData *head = [NSMutableData dataWithLength: 65536];
  unsigned char *b = [head mutableBytes];
  memcpy(b + 512, "EFI PART", 8);
  uint64_t lastLBA = 2047;		/* 1 MiB image */
  memcpy(b + 512 + 32, &lastLBA, 8);
  uint32_t blocks = 500;		/* 500 * 2048 < 1 MiB */
  memcpy(b + 32768 + 80, &blocks, 4);
  [head writeToFile: [dir stringByAppendingPathComponent: @"da0"]
    atomically: NO];
  NSString *devs = [NSString stringWithFormat: @"DEV_DIR='%@';", dir];

  PASS_EQUAL(Run([devs stringByAppendingString: @"source_bytes da0"],
    &status), @"1048576", "the length comes from the partition table");
  PASS_EQUAL(Run([devs stringByAppendingString:
    @"diskinfo() { echo \"$1 2048 968433664 472868\"; }; source_bytes nbiso"],
    &status), @"968433664", "a file started by the loader has its own size");
  Run([devs stringByAppendingString:
    @"dd if=/dev/zero of=\"$DEV_DIR/da1\" bs=65536 count=1 2>/dev/null;"
    @"source_bytes da1"], &status);
  PASS(status != 0, "no partition table: fails instead of guessing");
  uint32_t tooBig = 5000;
  memcpy(b + 32768 + 80, &tooBig, 4);
  [head writeToFile: [dir stringByAppendingPathComponent: @"da2"]
    atomically: NO];
  Run([devs stringByAppendingString: @"source_bytes da2"], &status);
  PASS(status != 0, "a volume larger than the table says: fails");

  [@"NAME=\"NextBSD\"\nVERSION=\"20270101094348\"\n" writeToFile:
    [dir stringByAppendingPathComponent: @"os-release"]
    atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  PASS_EQUAL(Run([NSString stringWithFormat:
    @"OS_RELEASE='%@/os-release'; image_name", dir], &status),
    @"gershwin-on-nextbsd-20270101094348-x86_64.iso", "file name");
  Run(@"OS_RELEASE=/nonexistent; image_name", &status);
  PASS(status != 0, "no version: fails");
  END_SET("the image on the live medium")

  START_SET("the disks a user is shown")
  PASS_EQUAL(Run(@"sysctl() { case $2 in kern.disks) echo 'cd0 da0 da1 da2';;"
    @" *) printf '0 DISK da2 9000000000 512 hd 255 sc 63\\n"
    @"0 DISK da1 1000000 512 hd 255 sc 63\\n"
    @"0 DISK da0 8000000000 512 hd 255 sc 63\\n"
    @"1 LABEL iso9660/GERSHWIN 900000000 2048 i 0 o 0\\n';; esac; };"
    @"glabel() { echo 'iso9660/GERSHWIN  N/A  da0'; }; mount() { :; };"
    @"swapinfo() { :; }; zpool() { :; };"
    @"diskinfo() { return 1; }; geom() { echo '   descr: Stick'; };"
    @"list_disks", &status),
    @"[{\"devicePath\":\"/dev/da2\",\"name\":\"da2\","
    @"\"description\":\"Stick\",\"sizeBytes\":9000000000,"
    @"\"formattedSize\":\"\"}]",
    "not the medium or one too small, and without opening any");
  PASS_EQUAL(Run(@"sysctl() { case $2 in kern.geom.nbiso.disk) echo da2;;"
    @" *) echo '0 DISK da2 9000000000 512 hd 255 sc 63';; esac; };"
    @"glabel() { echo 'iso9660/GERSHWIN  N/A  nbiso'; }; mount() { :; };"
    @"swapinfo() { :; }; zpool() { :; }; disk_refusal da2", &status),
    @"the running system's image is on da2",
    "the disk with the ISO file this system runs from is refused");
  END_SET("the disks a user is shown")

  START_SET("file systems")
  Run(@"check_file_system fat32 4294967295 'ufs fat32'", &status);
  PASS(status == 0, "FAT32 holds a file just under 4 GB");
  Run(@"check_file_system fat32 4294967296 'ufs fat32'", &status);
  PASS(status != 0, "FAT32 does not hold 4 GB");
  Run(@"check_file_system zfs 1000 'ufs fat32'", &status);
  PASS(status != 0, "only what this system can make");
  Run(@"check_file_system ufs 1000 'ufs fat32'", &status);
  PASS(status == 0, "UFS");
  END_SET("file systems")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [pool release];
  return 0;
}
