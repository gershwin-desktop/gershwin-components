/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "LogEntry.h"

@protocol LogSourceDelegate;

// Whether a file in a log directory holds plain text log lines (.log, .txt,
// and the .stderr files launchd daemons write via StandardErrorPath)
BOOL LogSourceIsLogFileName(NSString *filename);

@interface LogSource : NSObject
{
    id<LogSourceDelegate> _delegate;
    NSString *_name;
    BOOL _active;
    NSThread *_readerThread;
}

- (id)initWithName:(NSString *)name;

- (void)setDelegate:(id<LogSourceDelegate>)delegate;
- (id<LogSourceDelegate>)delegate;

- (NSString *)name;
- (BOOL)isActive;
- (BOOL)isAvailable;  // Check if this log source is available on current system

- (void)start;
- (void)stop;

// Subclasses must override
- (void)readLogs;

@end

@protocol LogSourceDelegate <NSObject>
- (void)logSource:(LogSource *)source didReceiveLogEntry:(LogEntry *)entry;
- (void)logSource:(LogSource *)source didReceiveLogEntries:(NSArray *)entries;
- (void)logSource:(LogSource *)source didEncounterError:(NSError *)error;
@end

// Concrete implementations

@interface SystemdLogSource : LogSource
{
    NSTask *_journalctlTask;
    NSFileHandle *_journalOutput;
}
@end

// The Apple System Log store (NextBSD, Darwin), read through syslog(1)
// because the store is a binary database
@interface ASLLogSource : LogSource
{
    NSTask *_syslogTask;
    NSFileHandle *_syslogOutput;
}
+ (NSString *)storePath;
// The text file syslogd writes a copy of part of the store to
+ (NSString *)textMirrorPath;
- (LogEntry *)parseRawLine:(NSString *)line;
@end

@interface SyslogLogSource : LogSource
{
    NSString *_logFilePath;
    NSFileHandle *_fileHandle;
    unsigned long long _lastPosition;
    BOOL _watching;
    BOOL _rearmScheduled;
}
- (id)initWithLogFilePath:(NSString *)path;
- (NSString *)logFilePath;
- (void)handleFileData:(NSNotification *)notification;
@end

@interface KernelLogSource : LogSource
{
    NSTimer *_pollTimer;
    NSString *_lastContent;
}
@end

@interface ApplicationLogSource : LogSource
{
    NSString *_logDirectory;
    NSMutableDictionary *_fileHandles;  // filename -> NSFileHandle
    NSMutableDictionary *_filePositions;  // filename -> NSNumber (position)
    NSMutableDictionary *_handleToFile;  // NSFileHandle -> filename
    NSTimer *_scanTimer;
    unsigned long long _lastDirectoryMTime;
    NSSet *_excludedPaths;
}
- (id)initWithLogDirectory:(NSString *)directory;
// Files another source already reads, so their lines are not shown twice
- (void)setExcludedPaths:(NSSet *)paths;
- (void)handleFileData:(NSNotification *)notification;
- (void)scanForNewLogFiles;
@end
