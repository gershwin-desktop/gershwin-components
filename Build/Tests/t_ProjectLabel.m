/* t_ProjectLabel.m - ObjectTesting coverage for the label a project's folder
   gets by the result of its build. A script in place of the file manager's
   dsutil records how it was called.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <stdlib.h>
#include <unistd.h>
#include "../GWProjectLabel.m"

static NSString *Tool;

/* The tool the class finds: the script, or none. */
NSString *BWToolPath(NSString *name)
{
  return [name isEqualToString:@"dsutil"] ? Tool : nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_ProjectLabel-%d", (int)getpid()]];
  NSString *project = [root stringByAppendingPathComponent:@"My Project"];
  NSString *calls = [root stringByAppendingPathComponent:@"calls"];
  NSString *script = [root stringByAppendingPathComponent:@"dsutil"];
  NSString *error = nil;

  [fm createDirectoryAtPath:project withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSString stringWithFormat:
    @"#!/bin/sh\nprintf '%%s|' \"$@\" >> '%@'\n"
    @"if [ -e '%@.fail' ]; then echo 'dsutil: no room' >&2; exit 1; fi\n", calls, calls]
      writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  [fm setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:script error:NULL];

  START_SET("the label by the result")
    Tool = script;
    PASS([GWProjectLabel labelFolder:project forResult:GWBuildResultFailed error:&error]
           && [GWProjectLabel labelFolder:project forResult:GWBuildResultBuilt error:&error]
           && [GWProjectLabel labelFolder:project forResult:GWBuildResultLaunched error:&error],
         "the tool sets each label")
    NSString *expected = [NSString stringWithFormat:
      @"set-label|%@|red|set-label|%@|yellow|set-label|%@|green|", project, project, project];
    PASS_EQUAL([NSString stringWithContentsOfFile:calls encoding:NSUTF8StringEncoding error:NULL],
               expected, "failed is red, built is yellow, launched is green")
  END_SET("the label by the result")

  START_SET("no label")
    [fm createFileAtPath:[calls stringByAppendingString:@".fail"] contents:nil attributes:nil];
    PASS(![GWProjectLabel labelFolder:project forResult:GWBuildResultBuilt error:&error]
           && [error rangeOfString:@"no room"].location != NSNotFound,
         "a failure gives the tool's reason")
    Tool = nil;
    PASS(![GWProjectLabel labelFolder:project forResult:GWBuildResultBuilt error:&error]
           && [error rangeOfString:@"not installed"].location != NSNotFound,
         "a missing tool is said to be missing")
  END_SET("no label")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
