/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPCatalog.h"

static NSArray *
SPKnownCategories(void)
{
  return [NSArray arrayWithObjects: @"Personal", @"Hardware", @"Network",
    @"System", @"Other", nil];
}

NSString *
SPCategoryFor(NSString *label, NSString *declared)
{
  /* Third party panes often declare no category. */
  static const char *const keywords[4] = {
    "desktop dock theme appearance language security accessib font color",
    "display keyboard mouse printer sound energy",
    "internet network sharing bluetooth",
    "date default modifier account user startup volume"
  };
  NSString *lower = [label lowercaseString];
  NSUInteger i;

  if ([declared length])
    {
      return declared;
    }
  for (i = 0; i < 4; i++)
    {
      NSArray *words = [[NSString stringWithUTF8String: keywords[i]]
        componentsSeparatedByString: @" "];
      NSString *word;

      for (word in words)
        {
          if ([lower rangeOfString: word].location != NSNotFound)
            {
              return [SPKnownCategories() objectAtIndex: i];
            }
        }
    }
  return @"Other";
}

NSArray *
SPOrderCategories(NSArray *categories)
{
  NSMutableArray *ordered = [NSMutableArray array];
  NSArray *known = SPKnownCategories();
  NSString *name;

  for (name in known)
    {
      if ([categories containsObject: name])
        {
          [ordered addObject: name];
        }
    }
  for (name in categories)
    {
      if (![ordered containsObject: name])
        {
          [ordered addObject: name];
        }
    }
  return ordered;
}

NSString *
SPTargetFromArguments(NSArray *arguments)
{
  NSUInteger i;

  for (i = 1; i < [arguments count]; i++)
    {
      NSString *argument = [arguments objectAtIndex: i];

      if (![argument hasPrefix: @"-"])
        {
          return argument;
        }
      /* Defaults given as "-Name value", except the file to open. */
      if (![argument isEqualToString: @"-GSFilePath"])
        {
          i++;
        }
    }
  return nil;
}

BOOL
SPTargetMatches(NSString *target, NSString *identifier, NSString *path)
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];

  /* Callers of the former Modifier Keys pane mean its settings, which the
   * Keyboard pane holds. */
  if ([target isEqualToString: @"ModifierKeys"])
    {
      target = @"Keyboard";
    }
  return [target isEqualToString: identifier]
    || [target isEqualToString: name]
    || [[target stringByStandardizingPath]
         isEqualToString: [path stringByStandardizingPath]];
}

BOOL
SPLabelMatches(NSString *label, NSString *search)
{
  return [search length] == 0
    || [label rangeOfString: search
                    options: NSCaseInsensitiveSearch].location != NSNotFound;
}
