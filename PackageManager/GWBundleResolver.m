/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBundleResolver.h"
#import "GWPackageManager.h"
#import "PMLocalized.h"

@implementation GWBundleResolver
{
  NSDictionary *_provided;
  NSDictionary *_required;
  NSDictionary *_dependencies;
  NSSet *_hostLibraries;
}

+ (NSDictionary *)listsFromQueryOutput:(NSString *)output
{
  NSMutableDictionary *result = [NSMutableDictionary dictionary];

  for (NSString *line in [output componentsSeparatedByString:@"\n"])
    {
      NSRange space = [line rangeOfString:@" "];
      NSString *name;
      NSMutableArray *values;

      /* pkg prints an empty value for a package with nothing to list */
      if (space.location == NSNotFound || NSMaxRange(space) == [line length])
        {
          continue;
        }
      name = [line substringToIndex:space.location];
      values = result[name];
      if (values == nil)
        {
          values = result[name] = [NSMutableArray array];
        }
      [values addObject:[line substringFromIndex:NSMaxRange(space)]];
    }
  return result;
}

- (instancetype)initWithProvided:(NSDictionary *)provided
                        required:(NSDictionary *)required
                    dependencies:(NSDictionary *)dependencies
                   hostLibraries:(NSSet *)hostLibraries
{
  self = [super init];
  if (self)
    {
      _provided = [provided copy];
      _required = [required copy];
      _dependencies = [dependencies copy];
      _hostLibraries = [hostLibraries copy];
    }
  return self;
}

- (BOOL)hostProvidesAllOf:(NSString *)package
{
  NSArray *libraries = _provided[package];

  return [libraries count] > 0
    && [[NSSet setWithArray:libraries] isSubsetOfSet:_hostLibraries];
}

/*
 * Several packages may offer a library of one name, old versions kept for
 * compatibility among them; the one meant is the one depended on.
 */
- (NSString *)providerOf:(NSString *)library for:(NSString *)package
{
  for (NSString *dependency in _dependencies[package])
    {
      if ([_provided[dependency] containsObject:library])
        {
          return dependency;
        }
    }
  return [_provided[package] containsObject:library] ? package : nil;
}

- (NSSet *)packagesForRoots:(NSArray *)roots
                      extra:(NSArray *)extra
                      error:(NSError **)error
{
  NSMutableSet *taken = [NSMutableSet set];
  NSMutableArray *open = [NSMutableArray arrayWithArray:roots];
  NSMutableSet *missing = [NSMutableSet set];

  [open addObjectsFromArray:extra];
  while ([open count] > 0)
    {
      NSString *package = [open lastObject];

      [open removeLastObject];
      if ([taken containsObject:package]
          || (![extra containsObject:package] && [self hostProvidesAllOf:package]))
        {
          continue;
        }
      [taken addObject:package];
      for (NSString *library in _required[package])
        {
          if ([_hostLibraries containsObject:library])
            {
              continue;
            }
          NSString *provider = [self providerOf:library for:package];

          if (provider != nil)
            {
              [open addObject:provider];
            }
          else
            {
              [missing addObject:library];
            }
        }
      for (NSString *dependency in _dependencies[package])
        {
          /* a program loads some of its libraries by name only */
          if ([roots containsObject:package] || [_provided[dependency] count] == 0)
            {
              [open addObject:dependency];
            }
        }
    }

  if ([missing count] > 0)
    {
      if (error != NULL)
        {
          NSString *names = [[[missing allObjects]
            sortedArrayUsingSelector:@selector(compare:)]
              componentsJoinedByString:@", "];
          NSString *message = [NSString stringWithFormat:
            PMLocalized(@"No package provides %@."), names];

          *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                       code:1
                                   userInfo:@{ NSLocalizedDescriptionKey: message }];
        }
      return nil;
    }
  return taken;
}

@end
