/* t_CatalogLibraries.m - ObjectTesting coverage for the Libraries key of the
   build catalog: an application whose libraries live in repositories of
   their own gets them cloned into Libraries/, in the order listed, and a
   library that generates its makefile is configured right away.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CatalogEntry.h"
#include "../CatalogEntry.m"

/* Runs a shell command and reports whether it succeeded. */
static BOOL sh(NSString *command)
{
  return system([command UTF8String]) == 0;
}

/* Makes a local git repository holding the given files (name -> text). */
static NSString *makeRepository(NSString *root, NSString *name, NSDictionary *files)
{
  NSString *dir = [root stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  for (NSString *file in files)
    {
      [[files objectForKey: file] writeToFile: [dir stringByAppendingPathComponent: file]
                                   atomically: YES
                                     encoding: NSUTF8StringEncoding
                                        error: NULL];
    }
  sh([NSString stringWithFormat:
    @"cd '%@' && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -q -m init", dir]);
  return [@"file://" stringByAppendingString: dir];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_CatalogLibraries-%d", getpid()]];
  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];

  /* The catalog key is read as a list of URLs, and anything else is ignored. */
  NSString *catalog = [root stringByAppendingPathComponent: @"Catalog.plist"];
  NSArray *items = @[
    @{@"Name": @"Reader", @"GitURL": @"https://example.invalid/reader",
      @"IconURL": @"https://example.invalid/reader.png",
      @"Libraries": @[@"https://example.invalid/libs-feeds"]},
    @{@"Name": @"Plain", @"GitURL": @"https://example.invalid/plain",
      @"Libraries": @"not a list"}];
  [items writeToFile: catalog atomically: YES];
  NSArray *entries = [CatalogEntry loadCatalogFromPath: catalog];
  CatalogEntry *plain = [entries objectAtIndex: 0];
  CatalogEntry *reader = [entries objectAtIndex: 1];
  PASS([reader.libraries isEqual: @[@"https://example.invalid/libs-feeds"]],
       "Libraries is read from the catalog");
  PASS([reader.iconURL isEqual: @"https://example.invalid/reader.png"],
       "IconURL is read from the catalog");
  PASS(plain.iconURL == nil, "an entry without IconURL has none");
  PASS(plain.libraries == nil, "a Libraries value that is no list is ignored");
  PASS([plain fetchLibrariesIntoDirectory: root output: nil],
       "an entry without libraries fetches nothing and succeeds");
  PASS(![fm fileExistsAtPath: [root stringByAppendingPathComponent: @"Libraries"]],
       "no Libraries folder appears for an entry without libraries");

  /* Two libraries: the second is listed first on disk only by its number,
     and it generates its makefile with configure. */
  NSString *repos = [root stringByAppendingPathComponent: @"repos"];
  NSString *zeta = makeRepository(repos, @"libs-zeta",
    @{@"GNUmakefile": @"all:\n"});
  NSString *alpha = makeRepository(repos, @"libs-alpha",
    @{@"GNUmakefile.in": @"all:\n",
      @"configure": @"#!/bin/sh\ncp GNUmakefile.in GNUmakefile\n"});
  CatalogEntry *app = [[CatalogEntry alloc] init];
  app.name = @"App";
  app.libraries = @[zeta, alpha];
  NSString *clone = [root stringByAppendingPathComponent: @"clone"];
  [fm createDirectoryAtPath: clone withIntermediateDirectories: YES attributes: nil error: NULL];
  NSMutableArray *lines = [NSMutableArray array];
  BOOL fetched = [app fetchLibrariesIntoDirectory: clone output: ^(NSString *line) {
    [lines addObject: line];
  }];
  PASS(fetched, "both libraries are cloned");
  NSString *libs = [clone stringByAppendingPathComponent: @"Libraries"];
  NSArray *sorted = [[fm contentsOfDirectoryAtPath: libs error: NULL]
    sortedArrayUsingSelector: @selector(compare:)];
  PASS([sorted isEqual: (@[@"01-libs-zeta", @"02-libs-alpha"])],
       "sorted folder names keep the listed order");
  PASS([fm fileExistsAtPath: [libs stringByAppendingPathComponent: @"02-libs-alpha/GNUmakefile"]],
       "a library that generates its makefile is configured");
  PASS([lines count] >= 2, "progress is reported for each library");

  /* A library that cannot be cloned stops the fetch. */
  CatalogEntry *broken = [[CatalogEntry alloc] init];
  broken.name = @"Broken";
  broken.libraries = @[[@"file://" stringByAppendingString:
    [repos stringByAppendingPathComponent: @"no-such-library"]]];
  NSString *clone2 = [root stringByAppendingPathComponent: @"clone2"];
  [fm createDirectoryAtPath: clone2 withIntermediateDirectories: YES attributes: nil error: NULL];
  PASS(![broken fetchLibrariesIntoDirectory: clone2 output: nil],
       "a library that cannot be cloned makes the fetch fail");

  /* A placeholder's Install.plist says itself what to build. */
  NSString *placeholder = [root stringByAppendingPathComponent: @"Install.plist"];
  [@{@"build": @{@"Name": @"Maps", @"GitURL": @"https://example.invalid/maps",
                 @"MakefilePath": @"Maps/GNUmakefile"}}
    writeToFile: placeholder atomically: YES];
  CatalogEntry *recipe = [CatalogEntry entryFromInstallPlist: placeholder];
  PASS([recipe.name isEqual: @"Maps"]
       && [recipe.gitURL isEqual: @"https://example.invalid/maps"]
       && [recipe.makefilePath isEqual: @"Maps/GNUmakefile"],
       "a placeholder's recipe is read");
  [@{@"build": @{@"Name": @"Maps"}} writeToFile: placeholder atomically: YES];
  PASS([CatalogEntry entryFromInstallPlist: placeholder] == nil,
       "a recipe without a repository is refused");

  [app release];
  [broken release];
  [fm removeItemAtPath: root error: NULL];
  [arp release];
  return 0;
}
