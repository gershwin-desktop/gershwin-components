/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDownload.h"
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
    if (!ok) {
        return nil;
    }
    NSMutableString *text = [NSMutableString string];
    for (unsigned int i = 0; i < digestLength; i++) {
        [text appendFormat:@"%02x", digest[i]];
    }
    return text;
}

+ (long long)sizeOfURLString:(NSString *)urlString
{
    NSString *curl = BWToolPath(@"curl");
    if (curl == nil) {
        return 0;
    }
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:curl];
    [task setArguments:@[@"-fsIL", @"--proto", @"=http,https", @"--proto-redir", @"=http,https", @"--max-time", @"15",
                         @"-o", @"/dev/null", @"-w", @"%header{content-length}", @"--", urlString]];
    [task setStandardOutput:pipe];
    [task launch];
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding] autorelease];
    return [task terminationStatus] == 0 ? MAX(0, [text longLongValue]) : 0;
}

+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTDownloadProgress)progress
                    error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *expected = [sha256 lowercaseString];
    if ([[self sha256OfFile:path] isEqual:expected]) {
        return YES;
    }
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
    [task setArguments:@[@"-fsSL", @"--proto", @"=http,https", @"--proto-redir", @"=http,https",
                         @"--connect-timeout", @"30", @"--speed-time", @"60", @"--speed-limit", @"1",
                         @"-o", partial, @"--", urlString]];
    [task launch];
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
    NSString *problem = nil;
    BTDownloadError code = BTDownloadErrorFailed;
    if (canceled) {
        code = BTDownloadErrorCanceled;
        problem = NSLocalizedString(@"The download was stopped.", @"Error");
    } else if ([task terminationStatus] != 0) {
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The download from %@ failed (curl exit %d).", @"Error with server and status"),
            [[NSURL URLWithString:urlString] host], [task terminationStatus]];
    } else if (![[self sha256OfFile:partial] isEqual:expected]) {
        code = BTDownloadErrorChecksum;
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The file from %@ is not the one that was expected. It was deleted.",
                              @"Error with server"),
            [[NSURL URLWithString:urlString] host]];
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
