/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPrefix.h"

/**
 * Runs an installer and finds out when it is finished.  Its first process
 * alone does not tell, because some hand over to a copy of themselves, and
 * waiting for all of Wine does not either, because many start the program
 * they installed.
 */
@interface BTInstallerRun : NSObject
{
    BTPrefix *_prefix;
    int _exitStatus;
    BOOL _endRequested;
    NSTimeInterval _longestQuiet;
    BOOL _isStuck;
    void (^_question)(void);
}

- (id)initWithPrefix:(BTPrefix *)prefix;

/**
 * Starts Wine with the arguments and waits until no installer process is
 * left, then ends whatever else runs in the prefix, so call it on a
 * background thread.  NO when Wine cannot be started.
 */
- (BOOL)runWithArguments:(NSArray *)arguments folder:(NSString *)folder error:(NSError **)error;

/**
 * What the first process ended with.  Only the low eight bits of a Windows
 * exit code arrive here: 3010 is 194.
 */
@property (nonatomic, readonly) int exitStatus;

/**
 * Seconds a silent installer may go on without a sign of work, see
 * BTHangWatch; then it is ended.  0, as at first, waits forever.
 */
@property (nonatomic, assign) NSTimeInterval longestQuiet;
/** Called once when a silent installer waits for an answer in a window. */
@property (nonatomic, copy) void (^question)(void);
/** YES when it was ended for that reason; it did not succeed then. */
@property (nonatomic, readonly) BOOL isStuck;

/** Whether that is a success; codes are those besides 0 (NSNumber). */
- (BOOL)succeededWithCodes:(NSArray *)codes;
/** YES when finish ended it; the exit status then tells nothing. */
- (BOOL)isEndRequested;
/** From any thread: the person says that it is finished. */
- (void)finish;

/** What Wine is started with for an .exe or .msi file; options is one text or nil. */
+ (NSArray *)argumentsForInstaller:(NSString *)path options:(NSString *)options prefix:(BTPrefix *)prefix;

/** YES when a process with this command line belongs to an installation. */
+ (BOOL)isInstallerCommandLine:(NSString *)commandLine;

@end
