/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTDownloadSize.h"
#import "BTInstallation.h"

@class BTCatalogEntry;
@class BTCatalogStore;
@class BTInstaller;
@class BTManifest;
@class BTProgramNeighbors;
@class BTTask;

typedef NS_ENUM(NSInteger, BTUnexpectedFileAnswer) {
    /** Nobody was there to decide: an error. */
    BTUnexpectedFileRefuse,
    BTUnexpectedFileCancel,
    BTUnexpectedFileInstall
};

typedef NS_ENUM(NSInteger, BTFolderAnswer) {
    BTFolderAnswerCancel,
    BTFolderAnswerWhole,
    BTFolderAnswerOnlyFile
};

/**
 * Whoever shows a task: the terminal or a window.  Everything here is called
 * on the thread the task runs on, which waits for the answers.
 */
@protocol BTTaskDelegate <NSObject>
@optional
/** Where everything that happens from now on is written down. */
- (void)task:(BTTask *)task didBeginLogAtPath:(NSString *)path;
@required
/** What is being done now, for the person. */
- (void)task:(BTTask *)task didBegin:(NSString *)status;
/** How far the download is that began last. */
- (void)task:(BTTask *)task didDownload:(long long)done of:(long long)total;
/** YES when an installer asks the person in its own windows; finishInstaller is of use until NO. */
- (void)task:(BTTask *)task installerIsShown:(BOOL)isShown;
/** The name of the program became known. */
- (void)taskDidLearnName:(BTTask *)task;
/**
 * Before a setting of the system is changed as administrator so that Windows
 * programs can run.
 */
- (BOOL)taskMayPrepareComputer:(BTTask *)task;
/**
 * Before anything of this size is downloaded that all Windows programs share;
 * with what the program of the list needs besides, or nil for a file.
 */
- (BOOL)task:(BTTask *)task mayDownloadSupportOfSize:(long long)size withProgram:(BTDownloadSize *)all;
/** The installer is this large and was changed on the date, after the list was: it may not be the one of the list. */
- (BOOL)task:(BTTask *)task mayDownloadInstallerOfSize:(long long)size changedAt:(NSDate *)date;
/** The program did not work in our test; YES to install it all the same. */
- (BOOL)taskMayInstallFailedProgram:(BTTask *)task;
/** The installer has another checksum than the list says. */
- (BTUnexpectedFileAnswer)taskDidGetUnexpectedFile:(BTTask *)task;
/**
 * The administrator's password was not entered, so nothing can be installed
 * for all users; YES to install it for this person only.
 */
- (BOOL)taskMayInstallForThisUserOnly:(BTTask *)task;
/** Whether the program needs the folder it lies in; asked before anything else. */
- (BTFolderAnswer)task:(BTTask *)task askForFolder:(BTProgramNeighbors *)neighbors;
/** Which parts of Windows (BTPartMatch objects) to install. */
- (BTPartsAnswer)task:(BTTask *)task askForParts:(NSArray *)parts;
/** One of these BTProgramChoice objects, the likely one first; nil cancels. */
- (BTProgramChoice *)task:(BTTask *)task chooseProgram:(NSArray *)choices;
@end

/**
 * One program on its way from the list or a file to an application: gets
 * the shared Wine when it is not there, downloads, installs.  Needs no
 * display of its own, but the installer does.
 */
@interface BTTask : NSObject
{
    NSString *_path;
    NSString *_catalogIdentifier;
    NSString *_applicationPath;
    NSString *_wantedProgram;
    NSString *_name;
    NSArray *_missingFiles;
    id<BTTaskDelegate> _delegate;
    BTInstallation *_installation;
    BTManifest *_manifest;
    BTInstaller *_installer;
    BTDownloadSize *_downloadSize;
    BOOL _isSilent;
    BOOL _keepsUnfinished;
    BOOL _isCanceled;
}

/** An .exe, .msi or zip file, or a folder with a program inside. */
- (id)initWithPath:(NSString *)path;
/** A program of the winget list. */
- (id)initWithCatalogIdentifier:(NSString *)identifier;
/**
 * An application made before, perhaps on another computer: gets the shared
 * software it was made with when that is not here, in the same version.
 */
- (id)initWithApplicationPath:(NSString *)path;

/** Not retained. */
@property (nonatomic, assign) id<BTTaskDelegate> delegate;
/** Which one to start when there are several, such as "psftp.exe". */
@property (nonatomic, copy) NSString *wantedProgram;
/** Without the windows of the installer, as long as that works. */
@property (nonatomic, assign) BOOL isSilent;
@property (nonatomic, assign) BOOL keepsUnfinished;

@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSString *catalogIdentifier;
@property (nonatomic, readonly) NSString *applicationPath;
/** What to call the program so far; from any thread. */
@property (readonly) NSString *name;
/** BTMissingFile objects the finished program still lacks. */
@property (nonatomic, readonly) NSArray *missingFiles;

/** The path of the new application.  Takes minutes, so not on the main thread. */
- (NSString *)runWithError:(NSError **)error;
/** From any thread: the person says that the installer is finished. */
- (void)finishInstaller;
/** From any thread; nothing is left behind. */
- (void)cancel;
@property (readonly) BOOL isCanceled;

/** Identifiers of programs from the list that did not work in our tests. */
+ (NSArray *)failedIdentifiers;
/** What installing this program downloads, or nil when it cannot be looked up.  Waits. */
+ (BTDownloadSize *)downloadSizeOfEntry:(BTCatalogEntry *)entry fromList:(BTCatalogStore *)list;

/** Whether this only says that the person canceled. */
+ (BOOL)isCancellation:(NSError *)error;

@end
