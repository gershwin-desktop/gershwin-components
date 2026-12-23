/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTInstalledPrograms.h"
#import "BTPartInstaller.h"
#import "BTWineStore.h"

extern NSString * const BTInstallationErrorDomain;

@class BTInstallerRun;

typedef NS_ENUM(NSInteger, BTInstallationError) {
    /** The file is no Windows program or installer. */
    BTInstallationErrorFile = 1,
    /** The installer ended with an error or was canceled in its window. */
    BTInstallationErrorInstaller,
    BTInstallationErrorCanceled,
    /** It ended, but there is no program to start, or not the wanted one. */
    BTInstallationErrorNoProgram
};

/** Picks one of several BTProgramChoice objects; nil cancels. */
typedef BTProgramChoice *(^BTProgramChooser)(NSArray *choices);
typedef NS_ENUM(NSInteger, BTPartsAnswer) {
    BTPartsInstall,
    BTPartsSkip,
    BTPartsCancel
};
/** Asks whether these BTPartMatch objects are to be installed. */
typedef BTPartsAnswer (^BTPartsQuestion)(NSArray *parts);
/** Tells what is being done now, for the person. */
typedef void (^BTInstallationStatus)(NSString *text);
/** YES when an installer begins to ask the person in windows of its own, NO when it ended. */
typedef void (^BTInstallerShown)(BOOL isShown);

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
    NSString *_silentArguments;
    NSTimeInterval _longestQuiet;
    NSArray *_successCodes;
    BTPartInstaller *_partInstaller;
    BTPartsQuestion _partsQuestion;
    NSArray *_packageDependencies;
    BTProgramChooser _chooser;
    BTInstallationStatus _status;
    BTInstallerShown _installerShown;
    NSArray *_knownParts;
    NSDictionary *_environment;
    NSArray *_hiddenLibraries;
    NSString *_userSettings;
    BOOL _isInstaller;
    BOOL _keepsUnfinished;
    NSArray *_missingFiles;
    NSString *_wantedProgram;
    NSString *_pathInside;
    NSDictionary *_personalFolders;
    BTInstallerRun *_run;
    BOOL _isCanceled;
}

/**
 * path is an .exe or .msi file, a zip file or a folder with a program or an
 * installer inside; store the shared Wine, which has to be
 * installed, and launcherPath the program put into every application.
 */
- (id)initWithPath:(NSString *)path store:(BTWineStore *)store launcherPath:(NSString *)launcherPath;

/** Of the files it can start with, for an open panel. */
+ (NSArray *)fileExtensions;
/** ~/Applications. */
+ (NSString *)defaultFolder;
/** Where the application goes; the default folder unless set. */
@property (nonatomic, copy) NSString *folder;
/**
 * Whether the file installs a program or is one.  Told by the file itself
 * unless set; the list knows better.
 */
@property (nonatomic, assign) BOOL isInstaller;
/** Windows folder name -> path; the person's own unless set. */
@property (nonatomic, copy) NSDictionary *personalFolders;
/**
 * The file that is meant inside of a zip file or folder, as the list knows
 * it; isInstaller then speaks of this file.
 */
@property (nonatomic, copy) NSString *pathInside;
/** What the list calls the program; else the installer's own name is used. */
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *catalogIdentifier;
/** BTPartMatch objects it is known to need, whatever its files say. */
@property (nonatomic, copy) NSArray *knownParts;
/** Variables the finished program is started with, by name. */
@property (nonatomic, copy) NSDictionary *environment;
/** Libraries of Wine the finished program does not find, nil for none. */
@property (nonatomic, copy) NSArray *hiddenLibraries;
/** Added to every new Windows folder, see -[BTPrefix addUserSettings:error:]. */
@property (nonatomic, copy) NSString *userSettings;
/** As one text; nil gives it none. */
@property (nonatomic, copy) NSString *installerArguments;
/**
 * Set, such as "/S", to install without windows.  An installer that fails or
 * hangs that way is started again with installerArguments, because its
 * windows ask or say what is wrong.
 */
@property (nonatomic, copy) NSString *silentArguments;
/** Seconds without a sign of work that count as hanging. */
@property (nonatomic, assign) NSTimeInterval longestQuiet;
/** Exit codes besides 0 that mean success. */
@property (nonatomic, copy) NSArray *successCodes;
/**
 * The one to start, instead of asking: a file name such as "psftp.exe" or
 * the name of a shortcut.
 */
@property (nonatomic, copy) NSString *wantedProgram;
/** Asked only when several programs could be meant; without it, the first is taken. */
@property (nonatomic, copy) BTProgramChooser chooser;
/** Installs what the program lacks; without it that is only reported. */
@property (nonatomic, retain) BTPartInstaller *partInstaller;
/** Asked before; without it parts are installed. */
@property (nonatomic, copy) BTPartsQuestion partsQuestion;
/** Packages the list says have to be there before. */
@property (nonatomic, copy) NSArray *packageDependencies;
@property (nonatomic, copy) BTInstallationStatus status;
/** While it is shown, finishInstaller is worth offering. */
@property (nonatomic, copy) BTInstallerShown installerShown;
/** Leaves the hidden folder there when it fails, for a look inside. */
@property (nonatomic, assign) BOOL keepsUnfinished;

/** The path of the new application. */
- (NSString *)runWithError:(NSError **)error;
/** From any thread: the person says that the installer is finished. */
- (void)finishInstaller;
/** From any thread: ends the installer; nothing is left behind. */
- (void)cancel;

/** BTMissingFile objects: libraries the new program needs and nobody has. */
@property (nonatomic, readonly) NSArray *missingFiles;

/** Whether this can be opened at all; a folder always can. */
+ (BOOL)checkFileAtPath:(NSString *)path error:(NSError **)error;
/** "msi", "nullsoft", "inno" or "burn", as winget calls them, or nil. */
+ (NSString *)installerTypeOfFileAtPath:(NSString *)path;
/** YES for a file that installs a program, NO for the program itself. */
+ (BOOL)isInstallerAtPath:(NSString *)path;

@end
