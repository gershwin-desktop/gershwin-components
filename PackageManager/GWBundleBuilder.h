/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Makes an application bundle out of FreeBSD packages without installing
 * anything into the system: the packages are fetched as the user, unpacked
 * into the bundle, and the program sees them at /usr/local through
 * overlay-run. Only what this system does not ship is fetched.
 */
@interface GWBundleBuilder : NSObject

/* program is the name the packages give it, below /usr/local */
- (instancetype)initWithPackages:(NSArray *)packages
                  extraLibraries:(NSArray *)extraLibraries
                         program:(NSString *)program
                      bundlePath:(NSString *)bundlePath
                 resourcesFolder:(NSString *)resourcesFolder;

/* whether this computer can run such bundles */
+ (BOOL)isSupported;

/* variables the program is started with, unless the session sets them */
@property (copy) NSDictionary *programEnvironment;

/* told each command run and what it prints, on threads of the builder */
@property (copy) void (^outputLine)(NSString *line);

/* Blocks; progress is told what is being done, on the calling thread. */
- (BOOL)buildWithProgress:(void (^)(NSString *message))progress
                    error:(NSError **)error;

/* the text of the program's starter, kept apart for the tests */
+ (NSString *)launcherScriptForProgram:(NSString *)program
                         libraryFolder:(NSString *)folder
                           environment:(NSDictionary *)environment;

@end
