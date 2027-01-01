/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Ends every Windows program of this person at once, also those that Bottler
 * did not start.  Nothing is saved.  The launchers of the applications stay:
 * they notice the end and tidy up as after any other.
 */
@interface BTProgramEnd : NSObject

/** Whether any process of Wine runs, also one without a program. */
+ (BOOL)isAnythingRunning;
/** What the person would call the running programs, without Wine's own helpers. */
+ (NSArray *)programNames;
/**
 * Waits until none is left, since programs start others meanwhile.  Returns
 * the command lines of those that could not be ended.
 */
+ (NSArray *)endAll;

/** Whether the file a process runs is a loader or server of Wine, or the loader of our layers. */
+ (BOOL)isWineAtPath:(NSString *)path;
/** The name in a command line, or nil for a helper of Wine. */
+ (NSString *)programNameInCommandLine:(NSString *)line;

@end
