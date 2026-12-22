/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTWineStoreErrorDomain;

typedef NS_ENUM(NSInteger, BTWineStoreError) {
    BTWineStoreErrorCanceled = 1,
    BTWineStoreErrorDownload,
    /** What arrived is not the file that was asked for. */
    BTWineStoreErrorChecksum,
    BTWineStoreErrorUnpack,
    BTWineStoreErrorFile
};

/** Bytes that arrived of all; NO stops the download. */
typedef BOOL (^BTStoreProgress)(long long done, long long total);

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
- (BOOL)installParts:(NSArray *)parts progress:(BTStoreProgress)progress error:(NSError **)error;

/**
 * Paths, relative to the Wine folder, that are gone or are no longer as they
 * were installed; compares sizes and times, never contents, because it runs
 * before every start of a program.  Nil when there is no record.
 */
- (NSArray *)changedFiles;
/** Notes the present state of the Wine folder as the right one. */
- (BOOL)writeRecordWithError:(NSError **)error;

/** Lower-case hexadecimal SHA-256 of a file, or nil when it cannot be read. */
+ (NSString *)sha256OfFile:(NSString *)path;
/** Downloads one file; an existing file with the right checksum is used. */
+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTStoreProgress)progress
                    error:(NSError **)error;

@end
