/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DRINextBSDLinuxSetup.h"

static NSString *
readFile(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static void
writeFile(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  [text writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

static NSString *
freshRoot(NSString *base, NSString *name)
{
  NSString *root = [base stringByAppendingPathComponent: name];

  [[NSFileManager defaultManager] createDirectoryAtPath: root
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  return root;
}

int
main(void)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_NextBSDLinuxSetup.%d", (int)getpid()]];
  NSString *root;
  NSString *conf;
  NSString *error;
  BOOL kept;

  START_SET("a Linux root is what nextbsd-linux-bootstrap would refuse to erase")
    root = freshRoot(base, @"empty");
    PASS(![DRINextBSDLinuxSetup hasLinuxRootAtPath: root],
      "an empty folder (only the mount points an image ships) is no root");
    root = freshRoot(base, @"dpkg");
    writeFile([root stringByAppendingPathComponent: @"var/lib/dpkg/status"], @"");
    PASS([DRINextBSDLinuxSetup hasLinuxRootAtPath: root],
      "a dpkg status file makes it a root");
    root = freshRoot(base, @"osrelease");
    writeFile([root stringByAppendingPathComponent: @"etc/os-release"], @"ID=devuan\n");
    PASS([DRINextBSDLinuxSetup hasLinuxRootAtPath: root],
      "an os-release file makes it a root");
  END_SET("a Linux root is what nextbsd-linux-bootstrap would refuse to erase")

  START_SET("free space is read before the root folder exists")
    PASS([DRINextBSDLinuxSetup freeBytesForPath:
      [base stringByAppendingPathComponent: @"not/there/yet"]] > 0,
      "the nearest existing parent answers for a missing folder");
  END_SET("free space is read before the root folder exists")

  START_SET("asound.conf points ALSA at OSS")
    root = freshRoot(base, @"sound");
    conf = [root stringByAppendingPathComponent: @"etc/asound.conf"];
    error = [DRINextBSDLinuxSetup writeAsoundConfInRoot: root keptExisting: &kept];
    PASS(error != nil, "a root without etc is an error, not a guess");

    [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"etc"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    error = [DRINextBSDLinuxSetup writeAsoundConfInRoot: root keptExisting: &kept];
    PASS(error == nil && !kept, "a missing file is written");
    PASS([readFile(conf) rangeOfString: @"pcm.!default {\n    type oss\n    device /dev/dsp\n}"].location != NSNotFound,
      "playback goes to /dev/dsp through the oss plugin");
    PASS([readFile(conf) rangeOfString: @"ctl.!default {\n    type oss\n    device /dev/mixer\n}"].location != NSNotFound,
      "the mixer goes to /dev/mixer through the oss plugin");

    error = [DRINextBSDLinuxSetup writeAsoundConfInRoot: root keptExisting: &kept];
    PASS(error == nil && !kept, "running again over our own file changes nothing");

    writeFile(conf, @"pcm.!default { type hw; card 1 }\n");
    error = [DRINextBSDLinuxSetup writeAsoundConfInRoot: root keptExisting: &kept];
    PASS(error == nil && kept, "a file the user wrote is reported as kept");
    PASS_EQUAL(readFile(conf), @"pcm.!default { type hw; card 1 }\n",
      "and left as it was");
  END_SET("asound.conf points ALSA at OSS")

  [fm removeItemAtPath: base error: NULL];
  [pool release];
  return 0;
}
