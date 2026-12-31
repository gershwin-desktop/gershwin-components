/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * GWFreeBSDBackend - FreeBSD/pkg package manager backend.
 * Implements the GWPackageManagerBackend protocol for FreeBSD systems,
 * using pkg for package operations and file queries.
 */

#import <Foundation/Foundation.h>
#import "GWPackageManagerBackend.h"
#import "GWSystemCommandExecutor.h"

/* The setting every call of pkg gets with -o: without it pkg keeps a database
   of the files of all repository packages, a large download and slow to build,
   which nothing here asks for. */
extern NSString *const GWPkgSetting;

/* The arguments of a pkg call: the setting, then the command and its own. */
extern NSArray<NSString *> *GWPkgArguments(NSArray<NSString *> *command);

#pragma mark - GWFreeBSDBackend Interface

@interface GWFreeBSDBackend : NSObject <GWPackageManagerBackend>
{
@private
  NSString *_capturedErrorOutput;
}

- (instancetype)initWithExecutor:(id<GWSystemCommandExecutor>)executor;

@property (readonly, strong) id<GWSystemCommandExecutor> executor;

@end
