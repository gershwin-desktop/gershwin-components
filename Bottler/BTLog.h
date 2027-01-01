/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * What happened while a program was installed, kept in a file: the steps, the
 * programs that were started, all they printed and how they ended.  Without it
 * a failure inside Wine leaves nothing behind but "could not be prepared".
 * One log at a time belongs to a thread; the class methods write to it and do
 * nothing more than their work where there is none.
 */
@interface BTLog : NSObject
{
    NSString *_path;
    NSFileHandle *_file;
}

+ (NSString *)defaultFolder;
+ (BTLog *)beginInFolder:(NSString *)folder name:(NSString *)name error:(NSError **)error;
+ (void)note:(NSString *)text;
/** The log of this thread, or nil. */
+ (BTLog *)current;
/** For a further thread that works on the same installation, until -end there. */
- (void)useOnThisThread;
/** Starts task; its output goes into the log unless it is read elsewhere. */
+ (void)launch:(NSTask *)task collectingOutput:(BOOL)collects;
+ (void)ended:(NSTask *)task;

/** A line for the log at path, from a thread that has none of its own. */
+ (void)append:(NSString *)text toPath:(NSString *)path;

- (NSString *)path;
- (void)end;

@end

/** Reads a log while it grows, for the window that shows it. */
@interface BTLogTail : NSObject
{
    NSFileHandle *_file;
}

- (id)initWithPath:(NSString *)path;
/** The lines completed since the last call, or nil when there are none. */
- (NSString *)newText;

@end
