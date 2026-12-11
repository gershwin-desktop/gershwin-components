/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Preview.app: shows pictures and PDFs, as Preview on NeXTSTEP
 * (nextbsd/nextbsd#716).
 */

#import <AppKit/AppKit.h>
#import "PVController.h"

/* NSApp doesn't keep its delegate: this does, for as long as it runs. */
static PVController *controller;

int
main (int argc, const char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      controller = [[PVController alloc] init];
      [NSApp setDelegate: controller];
      [NSApp run];
    }
  return 0;
}
