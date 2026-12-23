/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTDownload.h"

@class BTPrefix;

extern NSString * const BTWineStoreErrorDomain;

typedef NS_ENUM(NSInteger, BTWineStoreError) {
    BTWineStoreErrorUnpack = 1,
    BTWineStoreErrorFile
};

/**
 * The Windows support all applications share, one folder per version below
 * ~/Library/Application Support/Bottler.  What to download is in Wine.plist.
 */
@interface BTWineStore : NSObject
{
    NSString *_directory;
    NSString *_version;
}

/** ~/Library/Application Support/Bottler. */
+ (NSString *)defaultDirectory;

- (id)initWithDirectory:(NSString *)directory version:(NSString *)version;

@property (nonatomic, readonly) NSString *version;
/** The folder with bin, lib and share of this version. */
- (NSString *)wineDirectory;
/** NO as long as an installation was not completed. */
- (BOOL)isInstalled;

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
/** Notes the present state of the Wine folder as the right one. */
- (BOOL)writeRecordWithError:(NSError **)error;

/* What another kind of store does differently. */
/** What installParts puts in place, whole or not at all; the Wine folder here. */
- (NSString *)installedFolder;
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
