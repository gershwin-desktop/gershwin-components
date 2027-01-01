/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDownload.h"
#import "BTLog.h"
#import "BWToolPath.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <openssl/evp.h>

NSString * const BTDownloadErrorDomain = @"io.github.gershwin-desktop.Bottler.Download";

static BOOL fail(NSError **error, BTDownloadError code, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTDownloadErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

static NSString *hexadecimal(const unsigned char *digest, unsigned int length)
{
    NSMutableString *text = [NSMutableString string];
    for (unsigned int i = 0; i < length; i++) {
        [text appendFormat:@"%02x", digest[i]];
    }
    return text;
}

@implementation BTDownload

+ (NSString *)sha256OfFile:(NSString *)path
{
    FILE *file = fopen([path fileSystemRepresentation], "r");
    if (file == NULL) {
        return nil;
    }
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    BOOL ok = context != NULL && EVP_DigestInit_ex(context, EVP_sha256(), NULL) == 1;
    unsigned char buffer[65536];
    size_t count;
    while (ok && (count = fread(buffer, 1, sizeof(buffer), file)) > 0) {
        ok = EVP_DigestUpdate(context, buffer, count) == 1;
    }
    ok = ok && !ferror(file);
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int digestLength = 0;
    ok = ok && EVP_DigestFinal_ex(context, digest, &digestLength) == 1;
    EVP_MD_CTX_free(context);
    fclose(file);
    return ok ? hexadecimal(digest, digestLength) : nil;
}

+ (NSString *)sha256OfData:(NSData *)data
{
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int length = 0;
    return EVP_Digest([data bytes], [data length], digest, &length, EVP_sha256(), NULL) == 1
        ? hexadecimal(digest, length) : nil;
}

/* What curl writes, or nil when it failed. */
static NSData *outputOfCurl(NSArray *arguments)
{
    NSString *curl = BWToolPath(@"curl");
    if (curl == nil) {
        return nil;
    }
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:curl];
    [task setArguments:[@[@"--proto", @"=http,https", @"--proto-redir", @"=http,https"]
        arrayByAddingObjectsFromArray:arguments]];
    [task setStandardOutput:pipe];
    [BTLog launch:task collectingOutput:NO];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    [BTLog ended:task];
    return [task terminationStatus] == 0 ? data : nil;
}

+ (long long)sizeOfURLString:(NSString *)urlString
{
    return [self sizeOfURLString:urlString changeDate:NULL];
}

+ (long long)sizeOfURLString:(NSString *)urlString changeDate:(NSDate **)date
{
    NSData *data = outputOfCurl(@[@"-fsIL", @"--max-time", @"15", @"-o", @"/dev/null",
                                  @"-w", @"%header{content-length}\n%header{last-modified}\n%header{content-type}", @"--", urlString]);
    NSString *text = [[[NSString alloc] initWithData:data ?: [NSData data] encoding:NSASCIIStringEncoding] autorelease];
    NSArray *lines = [text componentsSeparatedByString:@"\n"];
    if (date != NULL) {
        NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
        [formatter setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
        [formatter setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
        [formatter setDateFormat:@"EEE, dd MMM yyyy HH:mm:ss 'GMT'"];
        *date = [lines count] > 1 ? [formatter dateFromString:[lines objectAtIndex:1]] : nil;
    }
    if ([lines count] > 2 && [[[lines objectAtIndex:2] lowercaseString] hasPrefix:@"text/html"]) {
        return 0;
    }
    return MAX(0, [[lines objectAtIndex:0] longLongValue]);
}

+ (NSData *)dataOfURLString:(NSString *)urlString
{
    return outputOfCurl(@[@"-fsL", @"--max-time", @"10", @"--max-filesize", @"1000000", @"--", urlString]);
}

+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTDownloadProgress)progress
                    error:(NSError **)error
{
    return [self downloadURLString:urlString toPath:path sha256:sha256 size:size progress:progress
                    unexpectedFile:nil error:error];
}

+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTDownloadProgress)progress
           unexpectedFile:(BTDownloadUnexpectedFile)unexpectedFile
                    error:(NSError **)error
{
    /* One of its own, because parts are unpacked on another thread meanwhile
       and the shared one keeps state. */
    NSFileManager *fm = [[[NSFileManager alloc] init] autorelease];
    NSString *expected = [sha256 lowercaseString];
    if ([[self sha256OfFile:path] isEqual:expected]) {
        [BTLog note:[NSString stringWithFormat:@"already here: %@, from %@", path, urlString]];
        return YES;
    }
    [BTLog note:[NSString stringWithFormat:@"downloading %@ to %@", urlString, path]];
    NSString *curl = BWToolPath(@"curl");
    if (curl == nil) {
        return fail(error, BTDownloadErrorFailed,
                    NSLocalizedString(@"The download tool (curl) is missing.", @"Error"));
    }
    if (![fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
       withIntermediateDirectories:YES
                        attributes:nil
                             error:error]) {
        return NO;
    }
    if (size == 0 && progress != nil) {
        size = [self sizeOfURLString:urlString];
    }
    NSString *partial = [path stringByAppendingPathExtension:@"part"];
    [fm removeItemAtPath:partial error:NULL];
    /* Web addresses only: a list could otherwise name a file of this
       computer. */
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:curl];
    [task setArguments:@[@"-fsSL", @"-w", @"HTTP %{http_code}, %{size_download} bytes from %{url_effective}\n", @"--proto", @"=http,https", @"--proto-redir", @"=http,https",
                         @"--connect-timeout", @"30", @"--speed-time", @"60", @"--speed-limit", @"1",
                         @"-o", partial, @"--", urlString]];
    [BTLog launch:task collectingOutput:YES];
    BOOL canceled = NO;
    while ([task isRunning]) {
        [NSThread sleepForTimeInterval:0.1];
        long long done = (long long)[[fm attributesOfItemAtPath:partial error:NULL] fileSize];
        if (progress != nil && !canceled && !progress(done, size)) {
            canceled = YES;
            [task terminate];
        }
    }
    [task waitUntilExit];
    [BTLog ended:task];
    NSString *problem = nil;
    BTDownloadError code = BTDownloadErrorFailed;
    if (canceled) {
        code = BTDownloadErrorCanceled;
        problem = NSLocalizedString(@"The download was stopped.", @"Error");
    } else if ([task terminationStatus] == 18) {
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The download from %@ ended before it was complete. Try again.", @"Error with server"),
            [[NSURL URLWithString:urlString] host]];
    } else if ([task terminationStatus] != 0) {
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The download from %@ failed (curl exit %d).", @"Error with server and status"),
            [[NSURL URLWithString:urlString] host], [task terminationStatus]];
    } else if (![[self sha256OfFile:partial] isEqual:expected]) {
        if (unexpectedFile != nil && rename([partial fileSystemRepresentation], [path fileSystemRepresentation]) == 0) {
            NSError *reason = nil;
            if (unexpectedFile(path, &reason)) {
                return YES;
            }
            [fm removeItemAtPath:path error:NULL];
            if (reason != nil) {
                if (error != NULL) {
                    *error = reason;
                }
                return NO;
            }
        }
        code = BTDownloadErrorChecksum;
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The file from %@ was not used, because it is not the one the list describes. "
                              @"It may have been changed by its maker, damaged or tampered with.",
                              @"Error with server"),
            [[NSURL URLWithString:urlString] host]];
    }
    if (code == BTDownloadErrorChecksum) {
        [BTLog note:[NSString stringWithFormat:@"SHA-256 expected %@, got %@", expected,
            [self sha256OfFile:partial]]];
    }
    if (problem == nil && rename([partial fileSystemRepresentation], [path fileSystemRepresentation]) == 0) {
        return YES;
    }
    if (problem == nil) {
        code = BTDownloadErrorFile;
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The downloaded file could not be stored: %s.", @"Error with the reason"),
            strerror(errno)];
    }
    [fm removeItemAtPath:partial error:NULL];
    return fail(error, code, problem);
}

@end
