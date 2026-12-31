/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWSourceApp.h"

@implementation GWSourceApp
{
  NSString *_name;
  NSString *_plist;
}

- (instancetype)initWithName:(NSString *)name installPlist:(NSString *)plist
{
  if ((self = [super init]))
    {
      _name = [name copy];
      _plist = [plist copy];
    }
  return self;
}

- (NSString *)executableInDirectories:(NSArray *)directories
{
  NSString *bundle = [_name stringByAppendingPathExtension:@"app"];

  for (NSString *directory in directories)
    {
      NSString *program = [[directory stringByAppendingPathComponent:bundle]
                            stringByAppendingPathComponent:_name];
      if ([[NSFileManager defaultManager] isExecutableFileAtPath:program])
        {
          return program;
        }
    }
  return nil;
}

+ (NSArray *)applicationDirectories
{
  return NSSearchPathForDirectoriesInDomains(NSApplicationDirectory,
    NSUserDomainMask | NSLocalDomainMask | NSNetworkDomainMask, YES);
}

- (NSArray *)buildArguments
{
  return @[ @"-buildPlist", _plist, @"-autoInstallLaunch",
            /* The program is wanted now, whatever the user chose in Build. */
            @"-BuildSourcesOnly", @"NO" ];
}

@end
