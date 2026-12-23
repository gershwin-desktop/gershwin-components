/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGCatalog.h"
#import "AGApp.h"
#import "AGCategoryNames.h"

@implementation AGCatalog
{
  NSDictionary *_appsByName;
  /* By display name, since either spelling of a category is asked for. The
     sidebar asks for every category at once, so a walk over all apps for
     each of them would block the window with a large list. */
  NSDictionary<NSString *, NSArray<AGApp *> *> *_appsByCategory;
}

- (instancetype)initWithApps:(NSArray<AGApp *> *)apps fetchDate:(NSDate *)fetchDate
{
  self = [super init];
  if (self == nil)
    return nil;

  NSMutableArray *sorted = [NSMutableArray array];
  AGApp *app;
  for (app in apps)
    [sorted addObject:app];

  // Case-insensitive so an application whose name is written in capitals
  // does not collect at the front of the list. Not the localized compare:
  // with the base library's collation it still sorted by case.
  [sorted sortUsingComparator:^NSComparisonResult(AGApp *left, AGApp *right) {
    if ([left listGroup] != [right listGroup])
      {
        return ([left listGroup] < [right listGroup]) ? NSOrderedAscending : NSOrderedDescending;
      }
    NSComparisonResult result = [[left displayName] caseInsensitiveCompare:[right displayName]];
    if (result == NSOrderedSame)
      {
        result = [[left name] compare:[right name]];
      }
    return result;
  }];
  _apps = [sorted copy];
  _fetchDate = (fetchDate != nil) ? fetchDate : [NSDate date];

  NSMutableArray *categories = [NSMutableArray array];
  NSMutableSet *seenCategories = [NSMutableSet set];
  NSMutableDictionary *byCategory = [NSMutableDictionary dictionary];
  for (app in _apps)
    {
      NSString *category;
      for (category in [app categories])
        {
          NSString *shown = [AGCategoryNames displayNameForCategory:category];
          NSMutableArray *members = [byCategory objectForKey:shown];
          if (members == nil)
            {
              members = [NSMutableArray array];
              [byCategory setObject:members forKey:shown];
            }
          /* Two raw names of one app can be shown as the same. */
          if ([members lastObject] != app)
            {
              [members addObject:app];
            }
          if ([seenCategories containsObject:category])
            continue;
          [seenCategories addObject:category];
          [categories addObject:category];
        }
    }
  _categories = [AGCategoryNames sortedRawCategories:categories];
  _appsByCategory = byCategory;

  NSMutableDictionary *byName = [NSMutableDictionary dictionary];
  for (app in _apps)
    {
      NSString *key = [app name];
      if (key != nil && [byName objectForKey:key] == nil)
        [byName setObject:app forKey:key];
    }
  _appsByName = byName;

  return self;
}

- (AGApp *)appNamed:(NSString *)name
{
  if (name == nil)
    return nil;
  return [_appsByName objectForKey:name];
}

- (NSArray<AGApp *> *)appsToDiscover
{
  NSMutableArray *found = [NSMutableArray array];
  for (AGApp *app in _apps)
    {
      if ([app listGroup] == 0)
        {
          [found addObject:app];
        }
    }
  return found;
}

- (NSArray<AGApp *> *)appsInCategory:(NSString *)category
{
  if (category == nil)
    {
      return @[];
    }
  NSArray *members = [_appsByCategory objectForKey:[AGCategoryNames displayNameForCategory:category]];
  return (members != nil) ? members : @[];
}

+ (BOOL)app:(AGApp *)app isInCategory:(NSString *)category
{
  NSString *wanted = [AGCategoryNames displayNameForCategory:category];
  for (NSString *raw in [app categories])
    {
      if ([wanted isEqualToString:[AGCategoryNames displayNameForCategory:raw]])
        {
          return YES;
        }
    }
  return NO;
}

@end
