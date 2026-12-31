/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Which FreeBSD packages a program needs beyond what this system ships.
 * Libraries are followed by their names, so that a library the system has is
 * never fetched; packages without libraries (icons, schemas) come along with
 * whatever depends on them.
 */
@interface GWBundleResolver : NSObject

/* "name value" lines of pkg rquery, gathered by name. */
+ (NSDictionary *)listsFromQueryOutput:(NSString *)output;

/* All three are keyed by package name and list library or package names. */
- (instancetype)initWithProvided:(NSDictionary *)provided
                        required:(NSDictionary *)required
                    dependencies:(NSDictionary *)dependencies
                   hostLibraries:(NSSet *)hostLibraries;

/**
 * The packages for roots. Those named in extra are taken although the system
 * has a library of the same name, for one that lacks symbols the program
 * needs. nil and an error when some library is nowhere to be had.
 */
- (NSSet *)packagesForRoots:(NSArray *)roots
                      extra:(NSArray *)extra
                      error:(NSError **)error;

@end
