/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, BWDownloadResult) {
    BWDownloadFailed,
    /* The server has nothing newer; the cached file was left alone. */
    BWDownloadUnchanged,
    BWDownloadStored
};

/* Whether the file at this path is what was asked for and not, say, the
   sign-in page of a public network. */
typedef BOOL (^BWDownloadValidator)(NSString *path);

/* Keeps a local copy of a file on a web server up to date, and downloads it
   only when it changed: the server's ETag is kept beside the copy, in a file
   with ".etag" added to its name. */
@interface BWCachedDownload : NSObject

/* Waits for the download, so call it on a background thread. A cached copy is
   only ever replaced by a complete file the validator accepts. When the
   download failed, errorMessage (which may be NULL) says why, in words for
   the person using the application. */
+ (BWDownloadResult)downloadURLString:(NSString *)urlString
                          toCachePath:(NSString *)cachePath
                            validator:(BWDownloadValidator)validator
                         errorMessage:(NSString **)errorMessage;

/* Both read what curl -D wrote, which has the headers of every response on
   the way through redirects, and answer for the last one: 0 or nil when it
   does not say. */
+ (NSInteger)statusCodeFromHeaders:(NSString *)headers;
+ (NSString *)etagFromHeaders:(NSString *)headers;

@end
