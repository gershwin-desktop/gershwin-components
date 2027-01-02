/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "ThemeCatalog.h"

NSString *const ThemeBuiltInName = @"GNUstep";

@implementation ThemeInfo

- (id)initWithName:(NSString *)aName path:(NSString *)aPath
{
  self = [super init];
  if (self)
    {
      NSString *resources = [aPath stringByAppendingPathComponent: @"Resources"];

      name = [aName copy];
      path = [aPath copy];
      info = [[NSDictionary alloc] initWithContentsOfFile:
        [resources stringByAppendingPathComponent: @"Info-gnustep.plist"]];
      if (info == nil)
        {
          info = [[NSDictionary alloc] initWithContentsOfFile:
            [resources stringByAppendingPathComponent: @"Info.plist"]];
        }
    }
  return self;
}

- (void)dealloc
{
  [name release];
  [path release];
  [info release];
  [super dealloc];
}

- (NSString *)name
{
  return name;
}

- (NSString *)path
{
  return path;
}

/* The full path of a file in Resources, nil if there is none. */
- (NSString *)resource:(NSString *)file
{
  NSString *full;

  if (path == nil || [file length] == 0)
    {
      return nil;
    }
  full = [[path stringByAppendingPathComponent: @"Resources"]
    stringByAppendingPathComponent: file];
  return [[NSFileManager defaultManager] fileExistsAtPath: full] ? full : nil;
}

- (NSString *)iconPath
{
  NSString *declared = [info objectForKey: @"GSThemeIcon"];
  NSString *icon;

  /* GSThemeIcon is how themes name their own icon; the fixed names are for
   * themes that declare none. */
  if (declared != nil)
    {
      return [self resource: declared];
    }
  icon = [self resource: @"icon.tiff"];
  return icon ? icon : [self resource: @"icon.png"];
}

- (NSString *)previewPath
{
  return [self resource: [info objectForKey: @"GSThemePreview"]];
}

- (NSArray *)authors
{
  return [info objectForKey: @"GSThemeAuthors"];
}

- (NSString *)version
{
  return [[info objectForKey: @"GSThemeVersion"] description];
}

- (NSString *)license
{
  return [info objectForKey: @"GSThemeLicense"];
}

- (NSString *)details
{
  return [info objectForKey: @"GSThemeDetails"];
}

@end

static NSInteger CompareThemes(id a, id b, void *context)
{
  (void)context;
  return [[a name] caseInsensitiveCompare: [b name]];
}

@implementation ThemeCatalog

+ (NSArray *)themesInLibraries:(NSArray *)libraries
{
  NSFileManager *manager = [NSFileManager defaultManager];
  NSMutableDictionary *found = [NSMutableDictionary dictionary];
  NSMutableArray *themes;
  ThemeInfo *builtIn;
  NSUInteger i, j;

  for (i = 0; i < [libraries count]; i++)
    {
      NSString *directory = [[libraries objectAtIndex: i]
        stringByAppendingPathComponent: @"Themes"];
      NSArray *entries = [manager directoryContentsAtPath: directory];

      for (j = 0; j < [entries count]; j++)
        {
          NSString *entry = [entries objectAtIndex: j];
          NSString *name = [entry stringByDeletingPathExtension];
          ThemeInfo *theme;

          if (![[entry pathExtension] isEqualToString: @"theme"]
              || [name hasSuffix: @".backup"]
              || [name isEqualToString: ThemeBuiltInName]
              || [found objectForKey: name] != nil)
            {
              continue;
            }
          theme = [[ThemeInfo alloc] initWithName: name
            path: [directory stringByAppendingPathComponent: entry]];
          [found setObject: theme forKey: name];
          [theme release];
        }
    }

  themes = [NSMutableArray arrayWithArray:
    [[found allValues] sortedArrayUsingFunction: CompareThemes context: NULL]];
  builtIn = [[ThemeInfo alloc] initWithName: ThemeBuiltInName path: nil];
  [themes insertObject: builtIn atIndex: 0];
  [builtIn release];
  return themes;
}

+ (NSDictionary *)globalDomain:(NSDictionary *)domain
                  settingTheme:(NSString *)name
{
  NSMutableDictionary *result;

  result = [NSMutableDictionary dictionaryWithDictionary: domain];
  [result setObject: name forKey: @"GSTheme"];
  return result;
}

@end
