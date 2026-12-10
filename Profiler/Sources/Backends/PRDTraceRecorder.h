/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PRRecorder.h"

/* CPU time and heap allocations on the BSDs that ship DTrace (FreeBSD,
   NetBSD): the profile provider samples stacks, the pid provider weighs
   the allocation calls by their size. DTrace aggregates the stacks itself,
   so a recording has no time axis. */
@interface PRDTraceRecorder : PRRecorder

/* dtrace -c splits its command on white space and knows no quoting, so
   only words that are not empty and hold no white space reach the program
   unchanged. */
+ (BOOL)commandWordsSurviveSplitting:(NSArray *)words;

/* A /bin/sh script that runs the words as one program with exactly these
   arguments, for the words dtrace -c would split. */
+ (NSString *)launchScriptForCommandWords:(NSArray *)words;

@end
