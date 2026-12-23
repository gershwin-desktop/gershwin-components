/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTDownloadErrorDomain;

typedef NS_ENUM(NSInteger, BTDownloadError) {
    BTDownloadErrorCanceled = 1,
    BTDownloadErrorFailed,
    /** What arrived is not the file that was asked for. */
    BTDownloadErrorChecksum,
    BTDownloadErrorFile
};

/** Bytes that arrived of all; NO stops the download. */
typedef BOOL (^BTDownloadProgress)(long long done, long long total);

/** Files from the web whose SHA-256 is known beforehand. */
@interface BTDownload : NSObject

/** Lower-case hexadecimal SHA-256 of a file, or nil when it cannot be read. */
+ (NSString *)sha256OfFile:(NSString *)path;
/** How long the server says that the file is, or 0 when it does not say. */
+ (long long)sizeOfURLString:(NSString *)urlString;
/**
 * Waits for the download, so call it on a background thread.  An existing
 * file with the right checksum is used; any other is replaced.  size only
 * goes to the progress; when it is 0, the server is asked, which may not
 * know it either.
 */
+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTDownloadProgress)progress
                    error:(NSError **)error;

@end
