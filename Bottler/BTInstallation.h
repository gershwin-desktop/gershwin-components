/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTInstalledPrograms.h"
#import "BTWineStore.h"

extern NSString * const BTInstallationErrorDomain;

typedef NS_ENUM(NSInteger, BTInstallationError) {
    /** The file is no Windows program or installer. */
    BTInstallationErrorFile = 1,
    /** The installer was canceled or failed. */
    BTInstallationErrorInstaller,
    /** It ended, but there is no program to start. */
    BTInstallationErrorNoProgram,
    BTInstallationErrorSystem
};

/** Picks one of several BTProgramChoice objects; nil cancels. */
typedef BTProgramChoice *(^BTProgramChooser)(NSArray *choices);
/** Tells what is being done now, for the person. */
typedef void (^BTInstallationStatus)(NSString *text);

/**
 * Turns one installer or program file into an application.  It takes
 * minutes and waits all the time, so run it on a background thread.
 */
@interface BTInstallation : NSObject
{
    NSString *_path;
    BTWineStore *_store;
    NSString *_launcherPath;
    NSString *_folder;
    NSString *_name;
    NSString *_version;
    NSString *_catalogIdentifier;
    NSString *_installerArguments;
    NSArray *_successCodes;
    BTProgramChooser _chooser;
    BTInstallationStatus _status;
    BOOL _isInstaller;
    BOOL _keepsUnfinished;
    NSArray *_missingFiles;
    id _run;
}

/**
 * path is an .exe or .msi file, store the shared Wine, which has to be
 * installed, and launcherPath the program put into every application.
 */
- (id)initWithPath:(NSString *)path store:(BTWineStore *)store launcherPath:(NSString *)launcherPath;

/** Where the application goes; ~/Applications unless set. */
@property (nonatomic, copy) NSString *folder;
/**
 * Whether the file installs a program or is one.  Told by the file itself
 * unless set; the list knows better.
 */
@property (nonatomic, assign) BOOL isInstaller;
/** What the list calls the program; else the installer's own name is used. */
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *catalogIdentifier;
/** As one text, such as "/S"; nil shows the installer's windows. */
@property (nonatomic, copy) NSString *installerArguments;
/** Exit codes besides 0 that mean success. */
@property (nonatomic, copy) NSArray *successCodes;
/** Asked only when several programs could be meant; without it, the first is taken. */
@property (nonatomic, copy) BTProgramChooser chooser;
@property (nonatomic, copy) BTInstallationStatus status;
/** Leaves the hidden folder there when it fails, for a look inside. */
@property (nonatomic, assign) BOOL keepsUnfinished;

/** The path of the new application. */
- (NSString *)runWithError:(NSError **)error;
/** From any thread: the person says that the installer is finished. */
- (void)finishInstaller;

/** BTMissingFile objects: libraries the new program needs and nobody has. */
@property (nonatomic, readonly) NSArray *missingFiles;

/** YES for a file that installs a program, NO for the program itself. */
+ (BOOL)isInstallerAtPath:(NSString *)path;

@end
