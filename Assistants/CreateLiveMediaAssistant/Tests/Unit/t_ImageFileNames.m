/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Open With offers the assistant for every .xz, .gz or .zip file, since only
 * the last extension counts there; it takes only those that hold an image. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CLMStreamOperation.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *images = [NSArray arrayWithObjects:@"live.iso", @"live.img",
    @"live.iso.xz", @"live.img.xz", @"live.img.zip", @"LIVE.IMG.GZ",
    @"live.img.bz2", @"live.img.zst", @"live.img.lz", @"live.img.Z",
    @"anything.zip", nil];
  NSArray *others = [NSArray arrayWithObjects:@"source.tar.xz", @"notes.txt.gz",
    @"backup.xz", @"readme.txt", nil];
  NSString *name;

  for (name in images) {
    PASS([CLMStreamOperation isImageAssetName:name], "%s is taken as an image",
         [name UTF8String]);
  }
  for (name in others) {
    PASS([CLMStreamOperation isImageAssetName:name] == NO, "%s is refused",
         [name UTF8String]);
  }
  [arp release];
  return 0;
}
