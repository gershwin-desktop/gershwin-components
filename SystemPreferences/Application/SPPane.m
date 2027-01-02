/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SPPane.h"
#import "SPCatalog.h"

@implementation SPPane

- (NSString *)info:(NSString *)key
{
  id value = [[_bundle infoDictionary] objectForKey: key];

  return [value isKindOfClass: [NSString class]] ? value : nil;
}

/* Asks the pane's class whether it runs here.  One broken bundle must not
 * take the others down. */
- (void)checkCompatibility
{
  Class class = Nil;
  NSString *reason = nil;

  NS_DURING
    {
      class = [_bundle principalClass];
      if (class == Nil)
        {
          reason = NSLocalizedString(@"The pane could not be loaded.", @"");
        }
      else if ([class respondsToSelector: @selector(isCompatible)]
        && ![class isCompatible])
        {
          if ([class respondsToSelector: @selector(compatibilityReason)])
            {
              reason = [class compatibilityReason];
            }
          if (reason == nil)
            {
              reason = [self info: @"NSPrefPaneCompatibilityReason"];
            }
          if (reason == nil)
            {
              reason = NSLocalizedString(
                @"This pane does not work on this system.", @"");
            }
        }
    }
  NS_HANDLER
    {
      reason = [localException reason];
    }
  NS_ENDHANDLER
  if (reason != nil)
    {
      NSLog(@"%@ is disabled: %@", [_bundle bundlePath], reason);
    }
  _disabledReason = [reason copy];
}

- (id)initWithBundle:(NSBundle *)bundle
{
  self = [super init];
  if (self != nil)
    {
      _bundle = [bundle retain];
      [self checkCompatibility];
    }
  return self;
}

- (void)dealloc
{
  [_instance release];
  [_disabledReason release];
  [_bundle release];
  [super dealloc];
}

+ (NSArray *)installedPanes
{
  NSMutableArray *panes = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  NSArray *libraries = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
    NSUserDomainMask | NSLocalDomainMask | NSSystemDomainMask, YES);
  NSString *library;

  /* User before Local before System, so that a user's copy wins. */
  for (library in libraries)
    {
      NSString *directory
        = [library stringByAppendingPathComponent: @"Bundles"];
      NSString *entry;

      for (entry in [[NSFileManager defaultManager]
        directoryContentsAtPath: directory])
        {
          NSBundle *bundle;
          SPPane *pane;

          if (![[entry pathExtension] isEqualToString: @"prefPane"])
            {
              continue;
            }
          bundle = [NSBundle bundleWithPath:
            [directory stringByAppendingPathComponent: entry]];
          if ([bundle bundleIdentifier] == nil
            || [seen containsObject: [bundle bundleIdentifier]])
            {
              continue;
            }
          [seen addObject: [bundle bundleIdentifier]];
          pane = [[SPPane alloc] initWithBundle: bundle];
          [panes addObject: pane];
          [pane release];
        }
    }
  [panes sortUsingDescriptors: [NSArray arrayWithObject:
    [[[NSSortDescriptor alloc] initWithKey: @"label"
                                 ascending: YES
                                  selector: @selector(localizedCompare:)]
      autorelease]]];
  return panes;
}

- (NSString *)identifier
{
  return [_bundle bundleIdentifier];
}

- (NSString *)path
{
  return [_bundle bundlePath];
}

- (NSString *)label
{
  NSString *label = [self info: @"NSPrefPaneIconLabel"];

  if (label == nil)
    {
      label = [[[self path] lastPathComponent] stringByDeletingPathExtension];
    }
  return [_bundle localizedStringForKey: label value: label
                                  table: @"InfoPlist"];
}

- (NSString *)category
{
  /* Guessed from the untranslated label: the keywords are English. */
  return SPCategoryFor([self info: @"NSPrefPaneIconLabel"],
    [self info: @"NSPrefPaneCategory"]);
}

- (NSImage *)icon
{
  NSString *file = [self info: @"NSPrefPaneIconFile"];
  NSString *path = file ? [_bundle pathForImageResource: file] : nil;

  if (path == nil)
    {
      return [NSImage imageNamed: @"NSApplicationIcon"];
    }
  return [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
}

- (NSString *)disabledReason
{
  return _disabledReason;
}

- (NSPreferencePane *)instance
{
  if (_instance == nil && _disabledReason == nil)
    {
      NS_DURING
        {
          _instance = [[[_bundle principalClass] alloc]
            initWithBundle: _bundle];
        }
      NS_HANDLER
        {
          NSLog(@"%@: %@", [self path], localException);
        }
      NS_ENDHANDLER
    }
  return _instance;
}

- (BOOL)matchesTarget:(NSString *)target
{
  return SPTargetMatches(target, [self identifier], [self path]);
}

@end
