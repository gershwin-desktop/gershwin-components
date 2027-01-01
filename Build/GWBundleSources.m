/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBundleSources.h"

static NSString *const kRecipeName = @"GWBuild.plist";

static NSError *
GWSourcesError(NSString *message)
{
  return [NSError errorWithDomain: @"GWBundleSources"
                             code: 1
                         userInfo: [NSDictionary dictionaryWithObject: message
                                             forKey: NSLocalizedDescriptionKey]];
}

@implementation GWBundleSources

@synthesize directory = _directory;
@synthesize makefilePath = _makefilePath;
@synthesize makeArgs = _makeArgs;

+ (BOOL)copyTreeAt:(NSString *)root
      makefilePath:(NSString *)makefilePath
          makeArgs:(NSArray *)makeArgs
                to:(NSString *)destination
             error:(NSError **)error
{
  root = [root stringByStandardizingPath];
  makefilePath = [makefilePath stringByStandardizingPath];
  NSString *prefix = [root stringByAppendingString: @"/"];
  if (![makefilePath hasPrefix: prefix])
    {
      if (error)
        {
          *error = GWSourcesError([NSString stringWithFormat:
            @"%@ is not inside %@", makefilePath, root]);
        }
      return NO;
    }

  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath: destination
     withIntermediateDirectories: YES
                      attributes: nil
                           error: error])
    {
      return NO;
    }
  /* Makefiles fetch submodules while they build, and only a repository can.
     A catalog clone is shallow, so it stays small. */
  BOOL keepsRepository = [fm fileExistsAtPath:
    [root stringByAppendingPathComponent: @".gitmodules"]];
  NSDirectoryEnumerator *walk = [fm enumeratorAtPath: root];
  NSString *item;
  while ((item = [walk nextObject]) != nil)
    {
      /* History is not source and can dwarf it. */
      if (!keepsRepository && [[item lastPathComponent] isEqualToString: @".git"])
        {
          [walk skipDescendents];
          continue;
        }
      NSString *from = [root stringByAppendingPathComponent: item];
      NSString *to = [destination stringByAppendingPathComponent: item];
      NSString *type = [[walk fileAttributes] fileType];
      BOOL ok;
      if ([type isEqualToString: NSFileTypeDirectory])
        {
          ok = [fm createDirectoryAtPath: to
             withIntermediateDirectories: YES
                              attributes: nil
                                   error: error];
        }
      else
        {
          ok = [fm copyItemAtPath: from toPath: to error: error];
        }
      if (!ok)
        {
          return NO;
        }
    }

  NSDictionary *recipe = [NSDictionary dictionaryWithObjectsAndKeys:
    [makefilePath substringFromIndex: [prefix length]], @"MakefilePath",
    makeArgs ? makeArgs : [NSArray array], @"MakeArgs",
    nil];
  if (![recipe writeToFile: [destination stringByAppendingPathComponent: kRecipeName]
                atomically: YES])
    {
      if (error)
        {
          *error = GWSourcesError(@"cannot write the build recipe");
        }
      return NO;
    }
  return YES;
}

+ (instancetype)sourcesInBundle:(NSString *)bundlePath
{
  NSString *directory = [bundlePath stringByAppendingPathComponent: @"Resources/Sources"];
  NSDictionary *recipe = [NSDictionary dictionaryWithContentsOfFile:
    [directory stringByAppendingPathComponent: kRecipeName]];
  NSString *relative = [recipe objectForKey: @"MakefilePath"];
  if (relative == nil)
    {
      return nil;
    }
  NSString *makefile = [directory stringByAppendingPathComponent: relative];
  if (![[NSFileManager defaultManager] fileExistsAtPath: makefile])
    {
      return nil;
    }
  GWBundleSources *sources = [[[self alloc] init] autorelease];
  sources->_directory = [directory copy];
  sources->_makefilePath = [makefile copy];
  sources->_makeArgs = [[recipe objectForKey: @"MakeArgs"] copy];
  return sources;
}

- (void)dealloc
{
  [_directory release];
  [_makefilePath release];
  [_makeArgs release];
  [super dealloc];
}

@end
