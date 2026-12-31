/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * An application Build compiles from the recipe in a placeholder: where a built
 * one is found and how Build is asked to make it.
 */
@interface GWSourceApp : NSObject

/** plist is the placeholder's Install.plist, which holds the recipe. */
- (instancetype)initWithName:(NSString *)name installPlist:(NSString *)plist;

/** The executable of the built application in the first of directories that
    has it, or nil. */
- (NSString *)executableInDirectories:(NSArray *)directories;

/**
 * Where Build installs and where a person may move an application.  The
 * system's own folders are left out: the placeholder of the same name lies
 * there and would start itself for ever.
 */
+ (NSArray *)applicationDirectories;

/** What Build is started with to build, install and open the application. */
- (NSArray *)buildArguments;

@end
