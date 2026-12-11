/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SystemDefaults.h"

NSString *const MSSystemDefaultKey = @"GSSystemDefault";

NSDictionary *
MSSystemDefaultApplications(void)
{
  /* Preview views and edits PDF pages; without this a wrapped browser
     or image program that lists PDF would open them. */
  return [NSDictionary dictionaryWithObjectsAndKeys:
    @"Preview.app", @"pdf",
    nil];
}

/* The entry of one extension, as it should be. */
static NSDictionary *
entryWithDefault(NSDictionary *entry, NSString *app)
{
  NSMutableDictionary *result;
  NSString *seeded = [entry objectForKey: MSSystemDefaultKey];
  NSString *viewer = [entry objectForKey: @"Viewer"];

  if ([entry objectForKey: @"Editor"] != nil)
    {
      /* The user chose an application; it is asked before any Viewer,
         so a default kept here would only linger unseen. */
      if (seeded == nil)
        {
          return entry;
        }
      result = [entry mutableCopy];
      if ([viewer isEqual: seeded])
        {
          [result removeObjectForKey: @"Viewer"];
        }
      [result removeObjectForKey: MSSystemDefaultKey];
      return result;
    }
  if (viewer != nil && [viewer isEqual: seeded] == NO)
    {
      /* A Viewer the user chose */
      return entry;
    }

  result = (entry != nil) ? [entry mutableCopy]
                          : [NSMutableDictionary dictionary];
  if (app != nil)
    {
      [result setObject: app forKey: @"Viewer"];
      [result setObject: app forKey: MSSystemDefaultKey];
    }
  else
    {
      [result removeObjectForKey: @"Viewer"];
      [result removeObjectForKey: MSSystemDefaultKey];
    }
  return result;
}

NSDictionary *
MSApplySystemDefaults(NSDictionary *prefs, NSDictionary *defaults,
                      NSSet *installedApps)
{
  NSMutableDictionary *result;
  NSMutableSet *exts;
  NSEnumerator *e;
  NSString *ext;

  result = (prefs != nil) ? [prefs mutableCopy]
                          : [NSMutableDictionary dictionary];

  /* Every extension with a default, and every one that had a default
     before, so stale ones are taken back. */
  exts = [NSMutableSet setWithArray: [defaults allKeys]];
  e = [prefs keyEnumerator];
  while ((ext = [e nextObject]) != nil)
    {
      id entry = [prefs objectForKey: ext];

      if ([entry isKindOfClass: [NSDictionary class]]
        && [entry objectForKey: MSSystemDefaultKey] != nil)
        {
          [exts addObject: ext];
        }
    }

  e = [exts objectEnumerator];
  while ((ext = [e nextObject]) != nil)
    {
      id entry = [prefs objectForKey: ext];
      NSString *app = [defaults objectForKey: ext];
      NSDictionary *updated;

      if (entry != nil && [entry isKindOfClass: [NSDictionary class]] == NO)
        {
          continue;
        }
      if (app != nil && [installedApps containsObject: app] == NO)
        {
          app = nil;
        }
      updated = entryWithDefault(entry, app);
      if ([updated count] == 0)
        {
          [result removeObjectForKey: ext];
        }
      else
        {
          [result setObject: updated forKey: ext];
        }
    }

  if ([result isEqual: (prefs != nil) ? prefs : [NSDictionary dictionary]])
    {
      return nil;
    }
  return result;
}
