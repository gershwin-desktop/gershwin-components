/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBundleTree.h"

@implementation GWBundleTree
{
  NSString *_root;
}

- (instancetype)initWithRoot:(NSString *)root
{
  self = [super init];
  if (self)
    {
      _root = [root copy];
    }
  return self;
}

- (BOOL)relativizeLinksWithError:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];

  for (NSString *name in [files enumeratorAtPath:_root])
    {
      NSString *path = [_root stringByAppendingPathComponent:name];
      NSString *target = [files pathContentOfSymbolicLinkAtPath:path];
      NSMutableString *relative = [NSMutableString string];
      NSUInteger depth, i;

      if (target == nil || ![target hasPrefix:@"/usr/local/"])
        {
          continue;
        }
      depth = [[name pathComponents] count] - 1;
      /* "../../lib/x" rather than a detour over the root of the tree */
      NSString *folder = [[name stringByDeletingLastPathComponent]
        stringByAppendingString:@"/"];
      NSArray *here = [folder pathComponents];
      NSArray *there = [[target substringFromIndex:1] pathComponents];
      NSUInteger common = 0;

      while (common + 1 < [here count] && common + 1 < [there count]
             && [here[common] isEqualToString:there[common]])
        {
          common++;
        }
      for (i = common; i < depth; i++)
        {
          [relative appendString:@"../"];
        }
      [relative appendString:[NSString pathWithComponents:
        [there subarrayWithRange:NSMakeRange(common, [there count] - common)]]];

      if (![files removeItemAtPath:path error:error]
          || ![files createSymbolicLinkAtPath:path
                          withDestinationPath:relative
                                        error:error])
        {
          return NO;
        }
    }
  return YES;
}

static BOOL isOneOf(NSString *name, NSSet *libraries)
{
  for (NSString *library in libraries)
    {
      if ([name isEqualToString:library]
          || [name hasPrefix:[library stringByAppendingString:@"."]])
        {
          return YES;
        }
    }
  return NO;
}

- (BOOL)removeLibrariesNamed:(NSSet *)names
                     keeping:(NSSet *)kept
                       error:(NSError **)error
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *lib = [_root stringByAppendingPathComponent:@"usr/local/lib"];

  for (NSString *name in [files contentsOfDirectoryAtPath:lib error:NULL])
    {
      if ([names containsObject:name] && !isOneOf(name, kept)
          && ![files removeItemAtPath:[lib stringByAppendingPathComponent:name]
                                error:error])
        {
          return NO;
        }
    }
  return YES;
}

@end
