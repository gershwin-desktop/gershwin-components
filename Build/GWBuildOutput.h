/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What the output of a running build tells. */
@interface GWBuildOutput : NSObject

/* How far a part of the build says it is, from the last line of output that
   begins with "[ 42%]" (CMake) or "[12/340]" (Ninja); -1 without one. Parts
   built by other tools have no files this application could count ahead. */
+ (NSInteger)percentInOutput:(NSString *)output;

@end
