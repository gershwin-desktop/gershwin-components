/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTPrefixErrorDomain;

/**
 * One program's own Windows folder, and the Wine processes that work in it.
 * Foundation only: the launcher inside every application uses it too.
 */
@interface BTPrefix : NSObject
{
    NSString *_directory;
    NSString *_wineDirectory;
}

- (id)initWithDirectory:(NSString *)directory wineDirectory:(NSString *)wineDirectory;

@property (nonatomic, readonly) NSString *directory;
@property (nonatomic, readonly) NSString *wineDirectory;
- (NSString *)winePath;
- (NSString *)wineServerPath;

/** The given environment with what every Wine process here needs. */
- (NSDictionary *)environmentWithBase:(NSDictionary *)base;

/** YES while any Wine process works in this folder. */
- (BOOL)isRunning;
/** Ends all of them at once, without asking the programs. */
- (void)stop;

/** "C:\..." or "Z:\..." for a path of this system. */
- (NSString *)windowsPathForPath:(NSString *)path;
/**
 * The path of a Windows path, found without regard to case.  Nil when
 * nothing is there or the drive is unknown.
 */
- (NSString *)pathForWindowsPath:(NSString *)windowsPath;

/** 96 is the normal size.  Only while nothing is running. */
- (BOOL)setDotsPerInch:(unsigned int)dotsPerInch error:(NSError **)error;

/**
 * Leads Documents, Downloads and the like of the Windows side to the
 * person's own folders.  They would otherwise lie inside the application,
 * and go to the Trash with it.
 */
- (BOOL)linkPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error;
/** Windows folder name -> path for the person using this computer. */
+ (NSDictionary *)personalFolders;

@end
