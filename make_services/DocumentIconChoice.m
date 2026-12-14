/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DocumentIconChoice.h"

static NSString *nonEmptyString(id value)
{
  if ([value isKindOfClass: [NSArray class]])
    {
      value = [(NSArray *)value count] > 0 ? [(NSArray *)value objectAtIndex: 0] : nil;
    }
  if ([value isKindOfClass: [NSString class]] && [(NSString *)value length] > 0)
    {
      return value;
    }
  return nil;
}

NSString *MSIconFileOfType(NSDictionary *type)
{
  NSString *file = nonEmptyString([type objectForKey: @"NSIcon"]);
  if (file == nil)
    {
      file = nonEmptyString([type objectForKey: @"CFBundleTypeIconFile"]);
    }
  return file;
}

NSString *MSIconFileOfApplication(NSDictionary *info)
{
  NSString *file = nonEmptyString([info objectForKey: @"NSIcon"]);
  if (file == nil)
    {
      file = nonEmptyString([info objectForKey: @"CFBundleIconFile"]);
    }
  return file;
}

/* Info files name the same icon with and without its extension
 * (CFBundleIconFile "Whisper", NSIcon "Whisper.png"). */
static NSString *iconName(NSString *file)
{
  return [[[file lastPathComponent] stringByDeletingPathExtension] lowercaseString];
}

BOOL MSTypeNeedsDocumentIcon(NSDictionary *type, NSDictionary *info)
{
  /* NSWorkspace shows the icon of any application declaring a type,
     whatever its role, so one that only accepts the files (role None)
     must not draw them as its documents. */
  if ([[type objectForKey: @"NSRole"] isEqual: @"None"])
    {
      return NO;
    }
  NSString *typeIcon = MSIconFileOfType(type);
  if (typeIcon == nil)
    {
      return YES;
    }
  NSString *appIcon = MSIconFileOfApplication(info);
  return appIcon != nil && [iconName(typeIcon) isEqualToString: iconName(appIcon)];
}

NSString *MSDocumentIconLabel(NSString *extension)
{
  return [extension uppercaseString];
}

BOOL MSDocumentIconIsCurrent(NSDate *icon, NSArray *sources)
{
  if (icon == nil)
    {
      return NO;
    }
  for (id source in sources)
    {
      if ([source isKindOfClass: [NSDate class]]
          && [(NSDate *)source compare: icon] == NSOrderedDescending)
        {
          return NO;
        }
    }
  return YES;
}

static NSDictionary *withoutIcon(NSDictionary *type)
{
  NSMutableDictionary *bare = [type mutableCopy];
  [bare removeObjectForKey: @"NSIcon"];
  [bare removeObjectForKey: @"CFBundleTypeIconFile"];
  return bare;
}

void MSPreferOwnDocumentIcons(NSDictionary *extensionsMap, NSDictionary *drawn)
{
  for (NSString *ext in extensionsMap)
    {
      NSMutableDictionary *apps = [extensionsMap objectForKey: ext];
      if (![apps isKindOfClass: [NSMutableDictionary class]])
        {
          continue;
        }
      BOOL someOwn = NO;
      for (NSString *app in apps)
        {
          NSString *icon = MSIconFileOfType([apps objectForKey: app]);
          if (icon != nil && [drawn objectForKey: icon] == nil)
            {
              someOwn = YES;
              break;
            }
        }
      if (!someOwn)
        {
          continue;
        }
      for (NSString *app in [apps allKeys])
        {
          NSDictionary *declared = [drawn objectForKey:
            MSIconFileOfType([apps objectForKey: app]) ?: @""];
          if (declared != nil)
            {
              [apps setObject: withoutIcon(declared) forKey: app];
            }
        }
    }
}
