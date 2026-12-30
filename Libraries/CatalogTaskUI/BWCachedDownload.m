/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWCachedDownload.h"
#import "BWToolPath.h"

/* Exit statuses documented in curl(1). */
enum {
    CurlCouldNotResolveHost = 6,
    CurlCouldNotConnect = 7,
    CurlTimedOut = 28
};

@implementation BWCachedDownload

/* Downloads into the two given files; returns what the person is told when
   nothing usable arrived. */
+ (NSString *)errorAfterRunningCurl:(NSString *)curlPath
                          arguments:(NSArray *)arguments
                        headersPath:(NSString *)headersPath
                               host:(NSString *)host
                            headers:(NSString **)headers
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:curlPath];
    [task setArguments:arguments];
    [task launch];
    [task waitUntilExit];
    int status = [task terminationStatus];
    [task release];

    /* A bare curl status tells the person nothing; name what they can act on
       for the ways a missing network shows itself. */
    if (status == CurlCouldNotResolveHost) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"Cannot find the server %@. Check that this computer is connected to the network.",
                              @"Catalog fetch error: host name not resolved"),
            host];
    }
    if (status == CurlCouldNotConnect || status == CurlTimedOut) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"Cannot connect to the server %@. Check the network connection and try again.",
                              @"Catalog fetch error: no connection"),
            host];
    }
    if (status != 0) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"Could not download the catalog from %@ (curl exit %d).",
                              @"Catalog fetch error with server and curl status"),
            host, status];
    }
    *headers = [NSString stringWithContentsOfFile:headersPath
                                         encoding:NSUTF8StringEncoding
                                            error:NULL];
    NSInteger code = [self statusCodeFromHeaders:*headers];
    if (code != 200 && code != 304) {
        return [NSString stringWithFormat:
            NSLocalizedString(@"The catalog server returned an error (HTTP %d).",
                              @"Catalog fetch error with status code"),
            (int)code];
    }
    return nil;
}

/* Puts the downloaded file in place of the cached one and remembers its
   ETag; returns what the person is told when that is not possible. */
+ (NSString *)errorAfterStoring:(NSString *)downloadPath
                    atCachePath:(NSString *)cachePath
                       etagPath:(NSString *)etagPath
                           etag:(NSString *)etag
                      validator:(BWDownloadValidator)validator
{
    NSData *data = [NSData dataWithContentsOfFile:downloadPath];
    if ([data length] == 0) {
        return NSLocalizedString(@"The downloaded catalog is empty.",
                                 @"Catalog fetch error: empty");
    }
    if (!validator(downloadPath)) {
        return NSLocalizedString(@"The downloaded catalog is not valid.",
                                 @"Catalog fetch error: not what was expected");
    }
    /* The old ETag goes first: left beside a new copy it would make the
       server call that copy unchanged for good. */
    [[NSFileManager defaultManager] removeItemAtPath:etagPath error:NULL];
    if (![data writeToFile:cachePath atomically:YES]) {
        return NSLocalizedString(@"The catalog cache directory is unavailable.",
                                 @"Catalog fetch error");
    }
    if (etag) {
        [etag writeToFile:etagPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }
    return nil;
}

+ (BWDownloadResult)downloadURLString:(NSString *)urlString
                          toCachePath:(NSString *)cachePath
                            validator:(BWDownloadValidator)validator
                         errorMessage:(NSString **)errorMessage
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *curlPath = BWToolPath(@"curl");
    NSString *error = nil;
    BWDownloadResult result = BWDownloadFailed;

    if (![NSURL URLWithString:urlString]) {
        error = NSLocalizedString(@"The catalog address is invalid.",
                                  @"Catalog fetch error");
    } else if (!curlPath) {
        error = NSLocalizedString(@"The catalog download tool (curl) is missing.",
                                  @"Catalog fetch error");
    } else if (!cachePath) {
        error = NSLocalizedString(@"The catalog cache directory is unavailable.",
                                  @"Catalog fetch error");
    } else {
        /* Two applications, or two windows of one, may download at a time. */
        NSString *partPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [[NSProcessInfo processInfo] globallyUniqueString]];
        NSString *downloadPath = [partPath stringByAppendingPathExtension:@"download"];
        NSString *headersPath = [partPath stringByAppendingPathExtension:@"headers"];

        /* Track the file by its content-derived ETag so we only re-download
           when it actually changes. raw.githubusercontent branch refs report a
           Last-Modified that does NOT track the latest commit, so If-Modified-Since
           style checks are unreliable; the ETag is content-derived and stable. */
        NSString *etagPath = [cachePath stringByAppendingString:@".etag"];
        NSMutableArray *args = [NSMutableArray arrayWithObject:@"-fsSL"];
        NSString *storedEtag = [NSString stringWithContentsOfFile:etagPath
                                                         encoding:NSUTF8StringEncoding
                                                            error:NULL];
        /* Without the copy an "unchanged" answer would leave nothing to show. */
        if ([storedEtag length] > 0 && [fm fileExistsAtPath:cachePath]) {
            [args addObject:@"-H"];
            [args addObject:[NSString stringWithFormat:@"If-None-Match: %@", storedEtag]];
        }
        [args addObjectsFromArray:@[@"-D", headersPath, @"-o", downloadPath, urlString]];

        /* libcurl (via the curl CLI) follows the GitHub raw 302 redirects that
           GNUstep's NSURLConnection cannot, so this path is reliable. */
        NSString *headers = nil;
        error = [self errorAfterRunningCurl:curlPath
                                  arguments:args
                                headersPath:headersPath
                                       host:[[NSURL URLWithString:urlString] host]
                                    headers:&headers];
        if (!error && [self statusCodeFromHeaders:headers] == 304) {
            result = BWDownloadUnchanged;
        } else if (!error) {
            error = [self errorAfterStoring:downloadPath
                                atCachePath:cachePath
                                   etagPath:etagPath
                                       etag:[self etagFromHeaders:headers]
                                  validator:validator];
            if (!error) {
                result = BWDownloadStored;
            }
        }
        [fm removeItemAtPath:downloadPath error:NULL];
        [fm removeItemAtPath:headersPath error:NULL];
    }

    if (errorMessage) {
        *errorMessage = error;
    }
    return result;
}

/* Parse the final HTTP status code from a curl -D header dump. With -L the dump
   contains every response's headers; we want the last HTTP/ line (the final,
   post-redirect response). Returns 0 if none is found. */
+ (NSInteger)statusCodeFromHeaders:(NSString *)headers
{
    if ([headers length] == 0) {
        return 0;
    }
    NSInteger code = 0;
    NSArray *lines = [headers componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        NSString *s = [line stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([s hasPrefix:@"HTTP/"]) {
            NSRange sp = [s rangeOfString:@" "];
            if (sp.location != NSNotFound) {
                NSString *num = [[s substringFromIndex:NSMaxRange(sp)]
                                    stringByTrimmingCharactersInSet:
                                      [NSCharacterSet whitespaceCharacterSet]];
                code = [num integerValue];
            }
        }
    }
    return code;
}

/* Extract the ETag: header of the last response from a curl -D header dump. */
+ (NSString *)etagFromHeaders:(NSString *)headers
{
    if ([headers length] == 0) {
        return nil;
    }
    NSString *etag = nil;
    NSArray *lines = [headers componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
        NSString *s = [line stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([s hasPrefix:@"HTTP/"]) {
            /* An ETag before this line belongs to a redirect, not to the file. */
            etag = nil;
        } else if ([[s lowercaseString] hasPrefix:@"etag:"]) {
            etag = [[s substringFromIndex:5]
                       stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    return etag;
}

@end
