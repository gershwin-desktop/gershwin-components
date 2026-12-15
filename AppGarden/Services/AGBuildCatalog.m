/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGBuildCatalog.h"
#import "AGApp.h"
#import "AGCatalog.h"
#import "AGFetch.h"

static NSString *const AGDefaultSourcesPath = @"/Developer/Library/Sources";
static NSString *const AGBuildCatalogURLString =
    @"https://raw.githubusercontent.com/gershwin-desktop/gershwin-components/refs/heads/dev/Build/Resources/Catalog.plist";
static const NSTimeInterval AGBuildCatalogMaxAge = 6.0 * 3600.0;

@implementation AGBuildCatalog

+ (NSString *)sourcesPath
{
  NSString *path = [[NSUserDefaults standardUserDefaults] stringForKey:@"AGSourcesPath"];
  return ([path length] > 0) ? path : AGDefaultSourcesPath;
}

+ (BOOL)sourcesAvailable
{
  BOOL isDirectory = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:[self sourcesPath]
                                              isDirectory:&isDirectory] && isDirectory;
}

+ (NSArray<AGApp *> *)appsFromEntries:(id)entries
{
  NSMutableArray<AGApp *> *apps = [NSMutableArray array];
  if (![entries isKindOfClass:[NSArray class]])
    return apps;
  for (id entry in entries)
    {
      AGApp *app = [[AGApp alloc] initWithBuildCatalogEntry:entry];
      if (app != nil)
        [apps addObject:app];
    }
  return apps;
}

+ (AGCatalog *)catalog:(AGCatalog *)catalog addingApps:(NSArray<AGApp *> *)apps
{
  if (catalog == nil || [apps count] == 0)
    return catalog;
  return [[AGCatalog alloc] initWithApps:[[catalog apps] arrayByAddingObjectsFromArray:apps]
                               fetchDate:[catalog fetchDate]];
}

+ (NSString *)cachePath
{
  return [NSHomeDirectory() stringByAppendingPathComponent:
      @"Library/Caches/io.github.gershwin-desktop.Build/Catalog.plist"];
}

/* Fetches the catalog into Build's cache when there is none or it is old.
   A catalog that does not parse never replaces one that does. */
+ (void)refreshCache
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *path = [self cachePath];
  NSDate *modified = [[fm attributesOfItemAtPath:path error:NULL] fileModificationDate];
  if (modified != nil && -[modified timeIntervalSinceNow] < AGBuildCatalogMaxAge)
    return;

  NSString *directory = [path stringByDeletingLastPathComponent];
  [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *etagPath = [path stringByAppendingString:@".etag"];
  NSString *tmpPath = [directory stringByAppendingPathComponent:
      [NSString stringWithFormat:@"Catalog-%@.tmp", [[NSUUID UUID] UUIDString]]];
  NSString *tmpEtag = [tmpPath stringByAppendingString:@".etag"];

  NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithObjects:
      @"-fsSL", @"--max-time", @"60", @"--etag-save", tmpEtag, nil];
  /* The ETag Build stored, which curl sends as If-None-Match: an unchanged
     catalog costs one round trip and no body. */
  if (modified != nil && [fm fileExistsAtPath:etagPath])
    {
      [arguments addObject:@"--etag-compare"];
      [arguments addObject:etagPath];
    }
  [arguments addObject:@"-o"];
  [arguments addObject:tmpPath];
  [arguments addObject:AGBuildCatalogURLString];

  int status = AGRunCurl(arguments, NULL);
  NSData *data = (status == 0) ? [NSData dataWithContentsOfFile:tmpPath] : nil;
  if (status == 0 && [data length] == 0 && modified != nil)
    {
      /* Not modified: the copy is current for another six hours. */
      [fm setAttributes:@{ NSFileModificationDate: [NSDate date] } ofItemAtPath:path error:NULL];
    }
  else if ([data length] > 0)
    {
      id parsed = [NSPropertyListSerialization propertyListWithData:data
                                                            options:NSPropertyListImmutable
                                                             format:NULL
                                                              error:NULL];
      if ([parsed isKindOfClass:[NSArray class]] && [data writeToFile:path atomically:YES])
        {
          NSString *etag = [NSString stringWithContentsOfFile:tmpEtag
                                                     encoding:NSUTF8StringEncoding
                                                        error:NULL];
          etag = [etag stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([etag length] > 0)
            [etag writeToFile:etagPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
  [fm removeItemAtPath:tmpPath error:NULL];
  [fm removeItemAtPath:tmpEtag error:NULL];
}

+ (NSArray<AGApp *> *)loadApps
{
  [self refreshCache];
  return [self appsFromEntries:[NSArray arrayWithContentsOfFile:[self cachePath]]];
}

+ (NSArray<NSString *> *)applicationRoots
{
  /* Build installs into the domain the project's makefile names, most often
   * LOCAL, and finds the result in these folders afterwards
   * (-installedAppPathForName: in Build/BuildController.m); looking in the
   * same ones means AppGarden calls an app installed exactly when Build
   * would launch it. */
  NSMutableArray<NSString *> *roots = [NSMutableArray array];
  NSSearchPathDomainMask domains[] = { NSSystemDomainMask, NSLocalDomainMask,
                                       NSUserDomainMask, NSNetworkDomainMask };
  NSUInteger index;
  for (index = 0; index < sizeof(domains) / sizeof(domains[0]); index++)
    {
      [roots addObjectsFromArray:
          NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domains[index], YES)];
      for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                                    domains[index], YES))
        {
          [roots addObject:[library stringByAppendingPathComponent:@"CoreServices/Applications"]];
        }
    }
  [roots addObjectsFromArray:@[ @"/System/Applications",
                                @"/System/Library/CoreServices/Applications",
                                @"/Local/Applications",
                                [@"~/Applications" stringByExpandingTildeInPath] ]];
  return roots;
}

+ (NSString *)installedAppPathForName:(NSString *)name inRoots:(NSArray<NSString *> *)roots
{
  if ([name length] == 0 || [name rangeOfString:@"/"].location != NSNotFound)
    {
      return nil;
    }
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *bundleName = [name stringByAppendingPathExtension:@"app"];
  for (NSString *root in roots)
    {
      BOOL isDirectory = NO;
      if ([root length] == 0 || ![fm fileExistsAtPath:root isDirectory:&isDirectory] || !isDirectory)
        {
          continue;
        }
      NSString *direct = [root stringByAppendingPathComponent:bundleName];
      if ([fm fileExistsAtPath:direct])
        {
          return direct;
        }
      /* One folder down too, since projects install into subfolders such as
       * Applications/Games. */
      for (NSString *entry in [fm contentsOfDirectoryAtPath:root error:NULL])
        {
          NSString *nested = [[root stringByAppendingPathComponent:entry]
                                stringByAppendingPathComponent:bundleName];
          if ([fm fileExistsAtPath:nested])
            {
              return nested;
            }
        }
    }
  return nil;
}

+ (NSString *)installedAppPathForName:(NSString *)name
{
  return [self installedAppPathForName:name inRoots:[self applicationRoots]];
}

@end
