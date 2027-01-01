/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The sources an application bundle carries in Resources/Sources, and the
   recipe (GWBuild.plist) that says how to compile them. */
@interface GWBundleSources : NSObject
{
  NSString *_directory;
  NSString *_makefilePath;
  NSArray *_makeArgs;
}

@property (readonly) NSString *directory;
@property (readonly) NSString *makefilePath;
@property (readonly) NSArray *makeArgs;

/* Copies root to destination, without version control data unless it has
   submodules, and writes the recipe there.  makefilePath must lie inside root. */
+ (BOOL)copyTreeAt:(NSString *)root
      makefilePath:(NSString *)makefilePath
          makeArgs:(NSArray *)makeArgs
                to:(NSString *)destination
             error:(NSError **)error;

/* nil when the bundle carries no recipe or its makefile is missing. */
+ (instancetype)sourcesInBundle:(NSString *)bundlePath;

@end
