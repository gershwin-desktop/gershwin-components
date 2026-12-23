/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** What one process has done since it started. */
@interface BTProcessWork : NSObject
{
    double _seconds;
    long long _written;
}

/** Processor time. */
@property (nonatomic, assign) double seconds;
/** Grows with everything it writes to a disk; the unit depends on the system. */
@property (nonatomic, assign) long long written;

@end

/** The processes of this person, above all those at work in one Windows folder. */
@interface BTProcessList : NSObject

/** Their numbers (NSNumber). */
+ (NSArray *)processes;
/** The file that it runs, as the system says, or nil when it has ended. */
+ (NSString *)executableOfProcess:(NSNumber *)process;
+ (NSString *)commandLineOfProcess:(NSNumber *)process;

/**
 * Command lines of all processes of this person that have the folder as
 * their WINEPREFIX.  Wine detaches its processes, so their parents tell
 * nothing.
 */
+ (NSArray *)commandLinesInPrefix:(NSString *)directory;
/**
 * BTProcessWork by process number (NSNumber), without Wine's own server,
 * which also writes and works when nobody else does.
 */
+ (NSDictionary *)workInPrefix:(NSString *)directory;

@end
