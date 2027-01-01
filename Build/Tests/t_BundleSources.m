/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../GWBundleSources.m"

static void
putFile(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES attributes: nil error: NULL];
  [text writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *root = [tmp stringByAppendingPathComponent: @"clone"];
  NSString *app = [tmp stringByAppendingPathComponent: @"App.app"];
  NSString *copy = [app stringByAppendingPathComponent: @"Resources/Sources"];
  NSError *error = nil;

  putFile([root stringByAppendingPathComponent: @"App/GNUmakefile"], @"APP_NAME = App\n");
  putFile([root stringByAppendingPathComponent: @"App/main.m"], @"int main(void) { return 0; }\n");
  putFile([root stringByAppendingPathComponent: @".git/HEAD"], @"ref: refs/heads/dev\n");

  PASS([GWBundleSources copyTreeAt: root
                      makefilePath: [root stringByAppendingPathComponent: @"App/GNUmakefile"]
                          makeArgs: [NSArray arrayWithObject: @"X=1"]
                                to: copy
                             error: &error], "the sources are copied");
  PASS([fm fileExistsAtPath: [copy stringByAppendingPathComponent: @"App/main.m"]],
       "a source file is there");
  PASS(![fm fileExistsAtPath: [copy stringByAppendingPathComponent: @".git"]],
       "version control data is left out");

  GWBundleSources *sources = [GWBundleSources sourcesInBundle: app];
  PASS_EQUAL([sources makefilePath], [copy stringByAppendingPathComponent: @"App/GNUmakefile"],
             "the recipe names the makefile");
  PASS_EQUAL([sources makeArgs], [NSArray arrayWithObject: @"X=1"], "and the make arguments");

  PASS([GWBundleSources sourcesInBundle: tmp] == nil, "a bundle without sources has none");
  PASS(![GWBundleSources copyTreeAt: root
                       makefilePath: @"/elsewhere/GNUmakefile"
                           makeArgs: nil
                                 to: [tmp stringByAppendingPathComponent: @"other"]
                              error: &error], "a makefile outside the tree is refused");

  /* A build that fetches submodules needs the repository to do so. */
  NSString *parts = [tmp stringByAppendingPathComponent: @"parts"];
  NSString *partsCopy = [tmp stringByAppendingPathComponent: @"partsCopy"];
  putFile([parts stringByAppendingPathComponent: @"GNUmakefile"], @"APP_NAME = App\n");
  putFile([parts stringByAppendingPathComponent: @".gitmodules"], @"[submodule \"x\"]\n");
  putFile([parts stringByAppendingPathComponent: @".git/HEAD"], @"ref: refs/heads/dev\n");
  PASS([GWBundleSources copyTreeAt: parts
                      makefilePath: [parts stringByAppendingPathComponent: @"GNUmakefile"]
                          makeArgs: nil
                                to: partsCopy
                             error: &error], "a tree with submodules is copied");
  PASS([fm fileExistsAtPath: [partsCopy stringByAppendingPathComponent: @".git/HEAD"]],
       "with its repository, so the submodules can still be fetched");

  [fm removeItemAtPath: tmp error: NULL];
  [pool release];
  return 0;
}
