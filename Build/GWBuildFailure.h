/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * GWBuildFailure - finds the lines in a failed build's output that say why
 * it failed, so the failure dialog can lead with them instead of with the
 * first lines of the output.
 */

#import <Foundation/Foundation.h>

@interface GWBuildFailure : NSObject

/* The compiler's and linker's errors (the first ten), or else the line
 * before make's first "***" line, or that line itself when nothing precedes
 * it. Empty when the output has neither. */
+ (NSArray<NSString *> *)reasonLinesInOutput:(NSString *)output;

@end
