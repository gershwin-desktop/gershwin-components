/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"
#import "BTDownload.h"
#import "BTManifest.h"

/**
 * The list of Windows programs as it was last downloaded, and the way from
 * one of them to its installer.  Everything here waits for the network, so
 * call it on a background thread.
 */
@interface BTCatalogStore : NSObject
{
    NSString *_directory;
}

/** ~/Library/Caches/Bottler. */
+ (NSString *)defaultDirectory;
- (id)initWithDirectory:(NSString *)directory;

/**
 * Fetches the list when the server has a newer one.  When it fails, the
 * list that is there stays usable.
 */
- (BOOL)refreshWithError:(NSError **)error;
/** Reads the stored list; an error when none was ever downloaded. */
- (BTCatalog *)catalogWithError:(NSError **)error;
/** When the stored list was written, to notice a newer one; nil without a list. */
- (NSDate *)catalogDate;

/** The manifest of the newest version, checked against the list. */
- (BTManifest *)manifestForEntry:(BTCatalogEntry *)entry error:(NSError **)error;
/**
 * When the list was last given this version, or nil when that is not known.
 * Only the history of the list knows: its server renews the dates of all files.
 */
- (NSDate *)dateOfManifest:(BTManifest *)manifest;
+ (NSDate *)dateWithHistory:(NSData *)data;
/**
 * Downloads an installer into the folder and returns its path; the name is
 * the one the address ends with.  unexpectedFile as for BTDownload.
 */
- (NSString *)downloadInstaller:(BTInstaller *)installer
                     intoFolder:(NSString *)folder
                       progress:(BTDownloadProgress)progress
                 unexpectedFile:(BTDownloadUnexpectedFile)unexpectedFile
                          error:(NSError **)error;

@end
