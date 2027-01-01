/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <sys/utsname.h>

static void
script(NSString *path, NSString *body)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [[@"#!/bin/sh\n" stringByAppendingString: body] writeToFile: path atomically: NO
    encoding: NSUTF8StringEncoding error: NULL];
  [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 0755]
                                                 forKey: NSFilePosixPermissions]
       ofItemAtPath: path error: NULL];
}

/* The platform directory launcher.sh looks for, by its rules: uname -s and
   the major release name the system, except on Linux. */
static NSString *
platformPrefix(void)
{
  struct utsname u;
  uname(&u);
  NSString *system = [[NSString stringWithUTF8String: u.sysname] lowercaseString];
  NSString *release = [NSString stringWithUTF8String: u.release];
  if ([system isEqualToString: @"linux"])
    {
      NSArray *lib = [[NSFileManager defaultManager] contentsOfDirectoryAtPath: @"/lib" error: NULL];
      NSString *os = @"linux_gnu";
      for (NSString *name in lib)
        {
          if ([name hasPrefix: @"ld-musl-"])
            {
              os = @"linux_musl";
            }
        }
      return [NSString stringWithFormat: @"%@-%s", os, u.machine];
    }
  if (![system isEqualToString: @"openbsd"])
    {
      release = [[release componentsSeparatedByString: @"."] objectAtIndex: 0];
    }
  return [NSString stringWithFormat: @"%@%@-%s", system, release, u.machine];
}

static NSString *
run(NSString *program, NSDictionary *extra, int *status)
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
    [[NSProcessInfo processInfo] environment]];
  [env addEntriesFromDictionary: extra];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [NSArray arrayWithObjects: program, @"a b", nil]];
  [task setEnvironment: env];
  [task setStandardOutput: pipe];
  [task setStandardError: pipe];
  [task launch];
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  *status = [task terminationStatus];
  return [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *app = [tmp stringByAppendingPathComponent: @"App.app"];
  NSString *launcher = [app stringByAppendingPathComponent: @"App"];
  NSString *libs = [tmp stringByAppendingPathComponent: @"libs"];
  int status;

  NSString *platform = [platformPrefix() stringByAppendingString: @"-objc2.2-base1.0"];
  [fm createDirectoryAtPath: libs withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"" writeToFile: [libs stringByAppendingPathComponent: @"libgnustep-base.so.1.0"]
        atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [fm createDirectoryAtPath: app withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm copyItemAtPath: @"../Resources/launcher.sh" toPath: launcher error: NULL];

  NSString *builder = [tmp stringByAppendingPathComponent: @"Build"];
  NSString *program = [[app stringByAppendingPathComponent: platform]
    stringByAppendingPathComponent: @"App"];
  script(builder, [NSString stringWithFormat:
    @"echo build $1\nmkdir -p '%@'\nprintf '#!/bin/sh\\necho ran \"$1\"\\n' > '%@'\nchmod 755 '%@'\n",
    [program stringByDeletingLastPathComponent], program, program]);
  NSDictionary *env = [NSDictionary dictionaryWithObjectsAndKeys:
    libs, @"GW_LIBRARY_DIRS", builder, @"GW_BUILD", nil];

  NSString *out = run(launcher, env, &status);
  PASS(status != 0 && [out rangeOfString: @"not built"].length > 0,
       "without sources a missing program is an error");

  [fm createDirectoryAtPath: [app stringByAppendingPathComponent: @"Resources/Sources"]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"" writeToFile: [app stringByAppendingPathComponent: @"Resources/Sources/GWBuild.plist"]
        atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  out = run(launcher, env, &status);
  PASS_EQUAL(out, @"build -buildBundle\nran a b\n",
             "with sources Build is asked first and the arguments survive");
  out = run(launcher, env, &status);
  PASS_EQUAL(out, @"ran a b\n", "a built program is started directly");

  [fm removeItemAtPath: tmp error: NULL];
  [pool release];
  return 0;
}
