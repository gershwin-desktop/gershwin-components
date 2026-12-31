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

@end
