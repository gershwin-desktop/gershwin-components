/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTPrefixErrorDomain;

/** Sets the error for a path that the system refused, with the reason it gave (errno); returns NO. */
BOOL BTPrefixFailAt(NSError **error, const char *path);

/**
 * One program's own Windows folder, and the Wine processes that work in it.
 * Foundation only: the launcher inside every application uses it too.
 */
@interface BTPrefix : NSObject
{
    NSString *_directory;
    NSString *_wineDirectory;
    NSArray *_hiddenLibraries;
}

- (id)initWithDirectory:(NSString *)directory wineDirectory:(NSString *)wineDirectory;

@property (nonatomic, readonly) NSString *directory;
@property (nonatomic, readonly) NSString *wineDirectory;
/** Libraries of Wine that programs do not find, without ".dll"; nil for none. */
@property (nonatomic, copy) NSArray *hiddenLibraries;
- (NSString *)winePath;
- (NSString *)wineServerPath;
/** Where Wine's changes really are: its registry, and new files.  The directory unless in layers. */
- (NSString *)writableDirectory;
/** The folders that drive C: consists of, the one with the changes first. */
- (NSArray *)driveFolders;
/** Of the person, as Windows programs see it. */
- (NSString *)userName;

/** The given environment with what every Wine process here needs. */
- (NSDictionary *)environmentWithBase:(NSDictionary *)base;

/** Fills the folder with a fresh Windows; takes seconds. */
- (BOOL)createWithError:(NSError **)error;
/** Does what waits for the next start of Windows, such as replacing files that were in use. */
- (BOOL)restartWithError:(NSError **)error;
/** Before a program is started, and once the last one has ended. */
- (BOOL)prepareForStartWithError:(NSError **)error;
- (BOOL)finishAfterEndWithError:(NSError **)error;
/** What makes a Windows folder that a program was installed in ready for its application. */
- (BOOL)finishWithPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error;
/** Moves what is in a folder of Windows to the person's own, and removes it. */
- (BOOL)emptyFolder:(NSString *)folder into:(NSString *)personal error:(NSError **)error;
/**
 * A Windows folder with everything of this one that programs of this
 * system can read and change as well: this one, unless it is in layers.
 * Nothing may run in it meanwhile, and it has to be left again.
 */
- (BTPrefix *)ordinaryFolderWithError:(NSError **)error;
/** Ends the use of the ordinary folder; what was changed there counts only when asked for. */
- (BOOL)leaveOrdinaryFolderKeepingChanges:(BOOL)keepsChanges error:(NSError **)error;
/** Adds a section in the form of Wine's user.reg; only while nothing runs in the folder. */
- (BOOL)addUserSettings:(NSString *)text error:(NSError **)error;

/**
 * Makes the links that Wine takes for its drives, in a folder for temporary
 * files, and leads the Windows folder there.  Foundation reads a file named
 * "c:" as a drive and loses it, so a program that copies or removes an
 * application with such files inside would never come to an end.  Needed
 * before Wine starts, as often as wanted.
 */
- (BOOL)prepareDrivesWithError:(NSError **)error;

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

/**
 * Existing folders that installers added to the ones Windows looks for
 * libraries in (PATH).  Read from the registry, so only while nothing is
 * running.
 */
- (NSArray *)searchFolders;

/** 96 is the normal size.  Only while nothing is running. */
- (BOOL)setDotsPerInch:(unsigned int)dotsPerInch error:(NSError **)error;

/**
 * Makes Windows programs as large as the others on this screen
 * (GSScaleFactor).  Needed before every start of one, an installer too.  Does
 * nothing while something is running: Wine reads the size only once.
 */
- (BOOL)useScreenScaleWithError:(NSError **)error;

/**
 * Leads Documents, Downloads and the like of the Windows side to the
 * person's own folders.  They would otherwise lie inside the application,
 * and go to the Trash with it.
 */
- (BOOL)linkPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error;
/** A folder of this name for temporary files that only this person can change; nil when it cannot be had. */
+ (NSString *)privateFolderNamed:(NSString *)name error:(NSError **)error;
/** The folder in /tmp that has the drives, which is made; nil when it cannot be had. */
- (NSString *)drivesFolderWithError:(NSError **)error;
/** Removes that folder, for a Windows folder that goes away while its application stays. */
- (BOOL)removeDrivesWithError:(NSError **)error;
/** Windows folder name -> path for the person using this computer. */
+ (NSDictionary *)personalFolders;

@end
