/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../ThemeCatalog.h"

static void MakeTheme(NSString *library, NSString *file, NSString *plist,
                      NSDictionary *info, NSArray *resources)
{
  NSString *directory = [[[library stringByAppendingPathComponent: @"Themes"]
    stringByAppendingPathComponent: file]
    stringByAppendingPathComponent: @"Resources"];
  NSUInteger i;

  [[NSFileManager defaultManager] createDirectoryAtPath: directory
    withIntermediateDirectories: YES attributes: nil error: NULL];
  if (info != nil)
    {
      [info writeToFile: [directory stringByAppendingPathComponent: plist]
             atomically: NO];
    }
  for (i = 0; i < [resources count]; i++)
    {
      [[NSData data] writeToFile:
        [directory stringByAppendingPathComponent: [resources objectAtIndex: i]]
                      atomically: NO];
    }
}

int main(void)
{
  CREATE_AUTORELEASE_POOL(pool);
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *user = [root stringByAppendingPathComponent: @"user"];
  NSString *system = [root stringByAppendingPathComponent: @"system"];
  NSArray *themes;
  ThemeInfo *t;

  MakeTheme(system, @"zeta.theme", @"Info-gnustep.plist",
    [NSDictionary dictionaryWithObjectsAndKeys:
      [NSArray arrayWithObject: @"A"], @"GSThemeAuthors",
      @"2", @"GSThemeVersion", @"BSD", @"GSThemeLicense",
      @"Nice", @"GSThemeDetails", @"p.png", @"GSThemePreview", nil],
    [NSArray arrayWithObjects: @"p.png", @"icon.png", nil]);
  MakeTheme(system, @"Alpha.theme", @"Info.plist",
    [NSDictionary dictionaryWithObjectsAndKeys:
      @"own.png", @"GSThemeIcon", @"gone.png", @"GSThemePreview", nil],
    [NSArray arrayWithObject: @"own.png"]);
  MakeTheme(user, @"zeta.theme", nil, nil,
    [NSArray arrayWithObjects: @"icon.png", @"icon.tiff", nil]);
  MakeTheme(system, @"Old.backup.theme", nil, nil, [NSArray array]);
  MakeTheme(system, @"GNUstep.theme", nil, nil, [NSArray array]);
  MakeTheme(system, @"notes.txt", nil, nil, [NSArray array]);

  START_SET("listing")
    themes = [ThemeCatalog themesInLibraries:
      [NSArray arrayWithObjects: user, system, nil]];
    PASS_EQUAL([themes valueForKey: @"name"],
      ([NSArray arrayWithObjects: @"GNUstep", @"Alpha", @"zeta", nil]),
      "built in first, then sorted, without duplicates and backups");
    t = [themes objectAtIndex: 0];
    PASS([t path] == nil && [t iconPath] == nil && [t authors] == nil,
         "the built-in theme has no files");
    t = [themes lastObject];
    PASS([[t path] hasPrefix: user], "the earlier library hides the later one");
    PASS([[t iconPath] hasSuffix: @"icon.tiff"], "icon.tiff before icon.png");
  END_SET("listing")

  START_SET("metadata")
    themes = [ThemeCatalog themesInLibraries: [NSArray arrayWithObject: system]];
    t = [themes lastObject];
    PASS_EQUAL([t authors], [NSArray arrayWithObject: @"A"], "authors");
    PASS_EQUAL([t version], @"2", "version");
    PASS_EQUAL([t license], @"BSD", "license");
    PASS_EQUAL([t details], @"Nice", "details");
    PASS([[t previewPath] hasSuffix: @"p.png"], "preview");
    PASS([[t iconPath] hasSuffix: @"icon.png"], "icon.png");
    t = [themes objectAtIndex: 1];
    PASS([[t iconPath] hasSuffix: @"own.png"], "declared icon, from Info.plist");
    PASS([t previewPath] == nil, "a preview file that is missing gives none");
  END_SET("metadata")

  START_SET("saving")
    NSDictionary *out = [ThemeCatalog
      globalDomain: [NSDictionary dictionaryWithObject: @"keep" forKey: @"Other"]
      settingTheme: @"GNUstep"];

    PASS_EQUAL([out objectForKey: @"GSTheme"], @"GNUstep", "built in is written");
    PASS_EQUAL([out objectForKey: @"Other"], @"keep", "other keys are kept");
  END_SET("saving")

  [[NSFileManager defaultManager] removeFileAtPath: root handler: nil];
  DESTROY(pool);
  return 0;
}
