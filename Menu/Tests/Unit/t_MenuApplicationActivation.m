/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which running program Menu brings forward itself when it is opened again:
   one that runs the bundle's executable, has an application menu and no
   window.  The processes are made up, so nothing needs to run. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuApplicationActivation.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *executables = @{ @10: @"/System/Applications/TextEdit.app/TextEdit",
                                 @20: @"/System/Applications/Terminal.app/Terminal",
                                 @30: @"/System/Applications/Terminal.app/Terminal" };
  NSString *(^lookup)(pid_t) = ^NSString *(pid_t pid) { return [executables objectForKey: @(pid)]; };
  NSString *terminal = @"/System/Applications/Terminal.app/Terminal";

  START_SET("the windowless process of a program")
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @10, @20 ], [NSSet set], lookup) == 20,
         "Terminal without a window is brought forward");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @10, @20 ], [NSSet setWithObject: @20], lookup) == 0,
         "Terminal with a window is left to its windows");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @20, @30 ], [NSSet setWithObject: @20], lookup) == 30,
         "of two copies, the one without a window");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @10 ], [NSSet set], lookup) == 0,
         "a program that does not run is launched as usual");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @40 ], [NSSet set], lookup) == 0,
         "a process whose executable cannot be read is not it");
    PASS(MenuWindowlessProcessForExecutable(nil, @[ @20 ], [NSSet set], lookup) == 0,
         "a bundle without an executable matches nothing");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @0, @-1, @"20" ], [NSSet set], lookup) == 0,
         "no process number, a negative one or a string is skipped");
    PASS(MenuWindowlessProcessForExecutable(terminal, @[ @20 ], [NSSet set], nil) == 0,
         "without a way to read executables nothing is found");
  END_SET("the windowless process of a program")

  START_SET("the executable of a bundle")
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_MenuApplicationActivation-%d", (int)getpid()]];
    NSString *bundle = [dir stringByAppendingPathComponent: @"Sample.app"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: [bundle stringByAppendingPathComponent: @"Resources"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    [@{ @"NSExecutable": @"Sample", @"CFBundleExecutable": @"Sample" }
      writeToFile: [bundle stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"] atomically: YES];
    [@"#!/bin/sh\n" writeToFile: [bundle stringByAppendingPathComponent: @"Sample"]
                     atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [fm setAttributes: @{ NSFilePosixPermissions: @0755 }
         ofItemAtPath: [bundle stringByAppendingPathComponent: @"Sample"] error: NULL];
    NSString *found = MenuBundleExecutablePath(bundle);
    PASS([[found lastPathComponent] isEqualToString: @"Sample"]
         && [found hasPrefix: @"/"], "the executable of a GNUstep bundle, as a full path");
    PASS(MenuBundleExecutablePath(nil) == nil, "no bundle has none");
    [fm removeItemAtPath: dir error: NULL];
  END_SET("the executable of a bundle")

  [pool release];
  return 0;
}
