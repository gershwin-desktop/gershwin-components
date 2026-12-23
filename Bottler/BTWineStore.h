/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTDownload.h"

@class BTAdministrator;
@class BTPrefix;

extern NSString * const BTWineStoreErrorDomain;

typedef NS_ENUM(NSInteger, BTWineStoreError) {
    BTWineStoreErrorUnpack = 1,
    BTWineStoreErrorFile,
    /** Nothing says where the parts of this version come from. */
    BTWineStoreErrorUnknownVersion
};

/**
 * The Windows support all applications share, one folder per version below
 * ~/Library/Application Support/Bottler.  What to download is in Wine.plist.
 */
@interface BTWineStore : NSObject
{
    NSString *_directory;
    NSString *_version;
    NSArray *_sourceFolders;
}

/** ~/Library/Application Support/Bottler. */
+ (NSString *)defaultDirectory;
/** The same for all users of the computer. */
+ (NSString *)systemDirectory;

- (id)initWithDirectory:(NSString *)directory version:(NSString *)version;

@property (nonatomic, readonly) NSString *version;
/** The folder with bin, lib and share of this version. */
- (NSString *)wineDirectory;
/** NO as long as an installation was not completed. */
- (BOOL)isInstalled;
/** YES when programs can be started: everything is there and as it was installed. */
- (BOOL)isReady;
/** YES when programs can be started, but this Bottler has something newer for them. */
- (BOOL)isOutdated;

/**
 * Folders with lists that say what to download (Wine.plist), searched in this
 * order for one of the wanted version.
 */
@property (nonatomic, copy) NSArray *sourceFolders;
/** The list with this name for a version, or nil. */
- (NSString *)sourceNamed:(NSString *)name version:(NSString *)version;
/** What to download, or nil when nothing says it for this version. */
- (NSArray *)partsWithError:(NSError **)error;
/** Copies the lists for an application, which then can get all of this again. */
- (BOOL)copySourcesIntoFolder:(NSString *)folder error:(NSError **)error;

/** YES when all users of the computer share it. */
- (BOOL)isSystemwide;
/** Where to install: for all users with the administrator's permission, or for this person with nil. */
- (void)installWithAdministrator:(BTAdministrator *)administrator;

/**
 * Downloads, checks and unpacks the parts (dictionaries with URL, Size,
 * SHA256 and Folder, the place below the Wine folder, empty for Wine
 * itself; what is no .tar.xz is stored there as it is) and records what is
 * there.  Nothing is left behind when it fails.  Waits, so call it on a
 * background thread.
 */
- (BOOL)installParts:(NSArray *)parts progress:(BTDownloadProgress)progress error:(NSError **)error;

/**
 * Paths, relative to the Wine folder, that are gone or are no longer as they
 * were installed; compares sizes and times, never contents, because it runs
 * before every start of a program.  Nil when there is no record.
 */
- (NSArray *)changedFiles;
/** What is still to be done after the parts are there. */
- (BOOL)prepareWithError:(NSError **)error;
/** Notes the present state of the Wine folder as the right one. */
- (BOOL)writeRecordWithError:(NSError **)error;

/* What another kind of store does differently. */
/** The entry with the key in the list with this name. */
- (NSArray *)partsFromSourceNamed:(NSString *)name version:(NSString *)version key:(NSString *)key
                            error:(NSError **)error;
/** The paths of the lists there are for this version. */
- (NSArray *)sources;
/** What installParts puts in place, whole or not at all; the Wine folder here. */
- (NSString *)installedFolder;
/** Puts the complete folder there, with its record. */
- (BOOL)placeFolder:(NSString *)folder error:(NSError **)error;
- (BOOL)recordFolder:(NSString *)folder inFile:(NSString *)path error:(NSError **)error;
/** The folder that is recorded, with the record beside it. */
- (NSString *)recordedFolder;
/** Where Wine belongs when the installed folder is still at another place. */
- (NSString *)wineFolderInFolder:(NSString *)folder;
/** Adds a part that has arrived to the folder that is to be installed. */
- (BOOL)addPart:(NSDictionary *)part archive:(NSString *)archive toFolder:(NSString *)folder
      workFolder:(NSString *)work error:(NSError **)error;
/** Adds what is no part, once all of them are there. */
- (BOOL)completeFolder:(NSString *)folder error:(NSError **)error;
/** Unpacks a .tar.xz; with names, only these files of it. */
- (BOOL)unpackArchive:(NSString *)archive files:(NSArray *)names intoFolder:(NSString *)folder error:(NSError **)error;

/** A fresh Windows to install a program in, whose files go into this folder. */
- (BTPrefix *)freshPrefixInDirectory:(NSString *)directory error:(NSError **)error;
/** What the Info.plist of a new application has to say about this store. */
- (NSDictionary *)infoForNewApplication;
/** The store that an application with this Info.plist was made with, or nil. */
+ (BTWineStore *)storeForApplicationInfo:(NSDictionary *)info;
/** The Windows of the application whose Resources folder and Info.plist these are. */
- (BTPrefix *)prefixInResources:(NSString *)resources info:(NSDictionary *)info error:(NSError **)error;

@end
