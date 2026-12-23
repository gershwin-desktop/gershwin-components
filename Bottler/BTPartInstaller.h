/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPartMatcher.h"
#import "BTPrefix.h"

@class BTInstallerRun;

extern NSString * const BTPartInstallerErrorDomain;

typedef NS_ENUM(NSInteger, BTPartInstallerError) {
    BTPartInstallerErrorFailed = 1,
    BTPartInstallerErrorCanceled,
    /** A program of this system that is needed for it is not installed. */
    BTPartInstallerErrorTool
};

/**
 * Finds and installs the parts of Windows a program needs and does not
 * bring along.  Waits for downloads and installers, so call it on a
 * background thread, and only on a Windows folder with its own files, not
 * with links into the shared Wine.
 */
@interface BTPartInstaller : NSObject
{
    BTPartMatcher *_matcher;
    NSString *_scriptPath;
    NSString *_cacheDirectory;
    BTInstallerRun *_run;
    BOOL _isCanceled;
}

/** The folder keeps downloads, so that the next program finds them there. */
- (id)initWithScriptPath:(NSString *)scriptPath
               rulesPath:(NSString *)rulesPath
          cacheDirectory:(NSString *)cacheDirectory
                   error:(NSError **)error;

/** BTPartMatch objects for BTMissingFile ones, each part once. */
- (NSArray *)partsForMissingFiles:(NSArray *)files;
- (BOOL)installPart:(BTPartMatch *)part inPrefix:(BTPrefix *)prefix error:(NSError **)error;
/** Asks the servers how much these BTPartMatch objects download from the winget list. */
- (BOOL)findDownloadSizesOfParts:(NSArray *)parts error:(NSError **)error;
/** Those of a manifest's dependencies that are installed; Wine has its own of the others. */
+ (NSArray *)neededPackages:(NSArray *)identifiers;
/**
 * What these BTPartMatch objects of winetricks and the packages download
 * when the folder does not have them yet; negative when no server told.
 */
+ (long long)downloadSizeOfParts:(NSArray *)parts packages:(NSArray *)identifiers cacheDirectory:(NSString *)folder;
/**
 * The newest version of a package of the winget list, without windows; for
 * programs of this kind when there are several.
 */
- (BOOL)installPackage:(NSString *)identifier architecture:(BTArchitecture)architecture inPrefix:(BTPrefix *)prefix error:(NSError **)error;
/** From any thread. */
- (void)cancel;

@end
