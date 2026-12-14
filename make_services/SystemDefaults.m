/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SystemDefaults.h"

NSString *const MSSystemDefaultKey = @"GSSystemDefault";

NSString *const MSSystemApplicationPrefix = @"io.github.gershwin-desktop.";

/* Where two system applications list the same type, the one earlier here
   opens it: Player plays a double-clicked sound file, while SoundLibrary
   would add it to a library; MarkdownReader is the Markdown reader, Help
   shows help books. Applications not listed come after, by name. */
static NSArray *
precedence(void)
{
  return [NSArray arrayWithObjects:
    @"Preview.app", @"Player.app", @"SoundLibrary.app",
    @"MarkdownReader.app", @"Help.app", nil];
}

/* Types a system application lists but should not open by default: an
   empty array means none of them. Whisper transcribes sound, it does not
   play it; plain text belongs to the text editor (TextEdit, not part of
   these components), not to Console's log viewer or to Help. OnDemand
   lists tgz, txz and tbz because some systems' packages use them, but
   most such files are plain archives, which an archive tool should open. */
static NSDictionary *
exclusions(void)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:
    [NSArray array], @"Whisper.app",
    [NSArray arrayWithObjects: @"txt", @"text", nil], @"Console.app",
    [NSArray arrayWithObjects: @"txt", @"text", nil], @"Help.app",
    [NSArray arrayWithObjects: @"tgz", @"txz", @"tbz", nil], @"OnDemand.app",
    nil];
}

static NSComparisonResult
compareByPrecedence(id a, id b, void *context)
{
  NSArray *order = (__bridge NSArray *)context;
  NSUInteger ia = [order indexOfObject: a];
  NSUInteger ib = [order indexOfObject: b];

  if (ia != ib)
    {
      return (ia < ib) ? NSOrderedAscending : NSOrderedDescending;
    }
  return [a compare: b];
}

NSDictionary *
MSSystemDefaultApplications(NSDictionary *extensionsMap, NSSet *systemApps)
{
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  NSArray *order = precedence();
  NSDictionary *excluded = exclusions();
  NSEnumerator *e = [extensionsMap keyEnumerator];
  NSString *ext;

  while ((ext = [e nextObject]) != nil)
    {
      id apps = [extensionsMap objectForKey: ext];
      NSMutableArray *candidates = [NSMutableArray array];
      NSEnumerator *a;
      NSString *app;

      /* "*" is the wildcard of applications that open anything */
      if ([ext isEqualToString: @"*"]
        || [apps isKindOfClass: [NSDictionary class]] == NO)
        {
          continue;
        }
      a = [apps keyEnumerator];
      while ((app = [a nextObject]) != nil)
        {
          NSArray *skip = [excluded objectForKey: app];

          if ([systemApps containsObject: app] == NO)
            {
              continue;
            }
          if (skip != nil && ([skip count] == 0 || [skip containsObject: ext]))
            {
              continue;
            }
          /* An application that only accepts the files is offered in
             Open With, never made the one that opens them. */
          if ([[[apps objectForKey: app] objectForKey: @"NSRole"] isEqual: @"None"])
            {
              continue;
            }
          [candidates addObject: app];
        }
      if ([candidates count] > 0)
        {
          [candidates sortUsingFunction: compareByPrecedence
                                context: (__bridge void *)order];
          [result setObject: [candidates objectAtIndex: 0]
                     forKey: [ext lowercaseString]];
        }
    }
  return result;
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
