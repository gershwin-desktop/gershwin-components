/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTManifest.h"

/**
 * Which Windows programs AppGarden has as native ones, from the list it
 * downloaded last.  Equal names say nothing: different makers use the same
 * one for different programs.  So a program counts as the same only when both
 * lists lead to the same GitHub repository.
 */
@interface BTNativePrograms : NSObject
{
    NSDictionary *_names;
}

/** Where AppGarden keeps its list; not there before AppGarden was opened once. */
+ (NSString *)defaultPath;
- (id)initWithPath:(NSString *)path;

/** "owner/name" in lower case, of the home page and of the installers. */
+ (NSArray *)repositoriesOfManifest:(BTManifest *)manifest;
/** What AppGarden calls the program from one of these repositories, or nil. */
- (NSString *)nameForRepositories:(NSArray *)repositories;

@end
