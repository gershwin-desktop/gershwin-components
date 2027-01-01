/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The environment the compiler and the makefiles of a built project run in. */
@interface GWBuildEnvironment : NSObject

/* environment with the X11 folders below root added to what the compiler,
   the linker and pkg-config search. */
+ (NSDictionary *)environment:(NSDictionary *)environment
          withLibrariesBelow:(NSString *)root;

/* The same for this process's environment on this system. */
+ (NSDictionary *)processEnvironment;

/* One processor stays free for the desktop, and each job gets 2 GB of the
   memory so that a small computer does not start swapping. */
+ (NSUInteger)jobsForProcessors:(NSUInteger)processors
                         memory:(unsigned long long)bytes;
+ (NSUInteger)jobs;

/* Arguments for /bin/sh that clean and then build with the given jobs. Not
   one make run: in parallel it would clean while it builds. */
+ (NSArray *)shellArgumentsForCleanBuildWithMake:(NSString *)make
                                       arguments:(NSArray *)arguments
                                            jobs:(NSUInteger)jobs;

@end
