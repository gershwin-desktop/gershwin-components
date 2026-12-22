/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWineStore.h"
#import "BWToolPath.h"

#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <openssl/evp.h>

NSString * const BTWineStoreErrorDomain = @"io.github.gershwin-desktop.Bottler.WineStore";

static BOOL fail(NSError **error, BTWineStoreError code, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTWineStoreErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

static long long nanosecondsOfChange(const struct stat *info)
{
    return (long long)info->st_mtim.tv_sec * 1000000000LL + info->st_mtim.tv_nsec;
}

@implementation BTWineStore

@synthesize version = _version;

+ (NSString *)defaultDirectory
{
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                             NSUserDomainMask, YES) objectAtIndex:0];
    return [support stringByAppendingPathComponent:@"Bottler"];
}

- (id)initWithDirectory:(NSString *)directory version:(NSString *)version
{
    self = [super init];
    if (self != nil) {
        _directory = [directory copy];
        _version = [version copy];
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [_version release];
    [super dealloc];
}

- (NSString *)wineDirectory
{
    return [[_directory stringByAppendingPathComponent:@"Wine"] stringByAppendingPathComponent:_version];
}

- (NSString *)recordPath
{
    return [[self wineDirectory] stringByAppendingPathExtension:@"files"];
}

- (BOOL)isInstalled
{
    return [[NSFileManager defaultManager] fileExistsAtPath:[self recordPath]];
}

#pragma mark - Record

- (BOOL)writeRecordWithError:(NSError **)error
{
    NSString *root = [self wineDirectory];
    char *roots[] = { (char *)[root fileSystemRepresentation], NULL };
    size_t rootLength = strlen(roots[0]);
    NSString *partial = [[self recordPath] stringByAppendingPathExtension:@"new"];
    FILE *file = fopen([partial fileSystemRepresentation], "w");
    FTS *walk = file == NULL ? NULL : fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    BOOL ok = walk != NULL;
    FTSENT *entry;
    errno = 0;
    while (ok && (entry = fts_read(walk)) != NULL) {
        if (entry->fts_info == FTS_F) {
            ok = fprintf(file, "%lld %lld %s\n", (long long)entry->fts_statp->st_size,
                         nanosecondsOfChange(entry->fts_statp), entry->fts_path + rootLength + 1) > 0;
        } else if (entry->fts_info == FTS_ERR || entry->fts_info == FTS_DNR || entry->fts_info == FTS_NS) {
            errno = entry->fts_errno;
            ok = NO;
        }
        if (ok) {
            errno = 0;
        }
    }
    ok = ok && errno == 0;
    int code = errno;
    if (walk != NULL) {
        fts_close(walk);
    }
    if (file != NULL && fclose(file) != 0 && ok) {
        code = errno;
        ok = NO;
    }
    if (ok && rename([partial fileSystemRepresentation], [[self recordPath] fileSystemRepresentation]) != 0) {
        code = errno;
        ok = NO;
    }
    if (!ok) {
        unlink([partial fileSystemRepresentation]);
        return fail(error, BTWineStoreErrorFile, [NSString stringWithFormat:
            NSLocalizedString(@"The Windows support could not be recorded: %s.", @"Error with the reason"),
            strerror(code)]);
    }
    return YES;
}

- (NSArray *)changedFiles
{
    FILE *file = fopen([[self recordPath] fileSystemRepresentation], "r");
    if (file == NULL) {
        return nil;
    }
    NSMutableArray *changed = [NSMutableArray array];
    NSString *root = [self wineDirectory];
    char *line = NULL;
    size_t capacity = 0;
    ssize_t length;
    int rootDescriptor = open([root fileSystemRepresentation], O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    while ((length = getline(&line, &capacity, file)) > 0) {
        long long size = 0;
        long long changedAt = 0;
        int nameStart = 0;
        struct stat info;
        line[strcspn(line, "\n")] = 0;
        if (sscanf(line, "%lld %lld %n", &size, &changedAt, &nameStart) != 2 || nameStart == 0) {
            [changed addObject:@(line)];
        } else if (rootDescriptor < 0
                   || fstatat(rootDescriptor, line + nameStart, &info, AT_SYMLINK_NOFOLLOW) != 0
                   || !S_ISREG(info.st_mode) || info.st_size != size
                   || nanosecondsOfChange(&info) != changedAt) {
            [changed addObject:@(line + nameStart)];
        }
    }
    if (rootDescriptor >= 0) {
        close(rootDescriptor);
    }
    free(line);
    fclose(file);
    return changed;
}

#pragma mark - Download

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

+ (BOOL)downloadURLString:(NSString *)urlString
                   toPath:(NSString *)path
                   sha256:(NSString *)sha256
                     size:(long long)size
                 progress:(BTStoreProgress)progress
                    error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *expected = [sha256 lowercaseString];
    if ([[self sha256OfFile:path] isEqual:expected]) {
        return YES;
    }
    NSString *curl = BWToolPath(@"curl");
    if (curl == nil) {
        return fail(error, BTWineStoreErrorDownload,
                    NSLocalizedString(@"The download tool (curl) is missing.", @"Error"));
    }
    if (![fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
       withIntermediateDirectories:YES
                        attributes:nil
                             error:error]) {
        return NO;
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
    BTWineStoreError code = BTWineStoreErrorDownload;
    if (canceled) {
        code = BTWineStoreErrorCanceled;
        problem = NSLocalizedString(@"The download was stopped.", @"Error");
    } else if ([task terminationStatus] != 0) {
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The download from %@ failed (curl exit %d).", @"Error with server and status"),
            [[NSURL URLWithString:urlString] host], [task terminationStatus]];
    } else if (![[self sha256OfFile:partial] isEqual:expected]) {
        code = BTWineStoreErrorChecksum;
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The file from %@ is not the one that was expected. It was deleted.",
                              @"Error with server"),
            [[NSURL URLWithString:urlString] host]];
    }
    if (problem == nil && rename([partial fileSystemRepresentation], [path fileSystemRepresentation]) == 0) {
        return YES;
    }
    if (problem == nil) {
        code = BTWineStoreErrorFile;
        problem = [NSString stringWithFormat:
            NSLocalizedString(@"The downloaded file could not be stored: %s.", @"Error with the reason"),
            strerror(errno)];
    }
    [fm removeItemAtPath:partial error:NULL];
    return fail(error, code, problem);
}

#pragma mark - Installation

- (BOOL)unpackArchive:(NSString *)archive intoFolder:(NSString *)folder error:(NSError **)error
{
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder
                                   withIntermediateDirectories:YES
                                                    attributes:nil
                                                         error:error]) {
        return NO;
    }
    NSString *tar = BWToolPath(@"tar");
    if (tar == nil) {
        return fail(error, BTWineStoreErrorUnpack,
                    NSLocalizedString(@"The archive tool (tar) is missing.", @"Error"));
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:tar];
    [task setArguments:@[@"-xJf", archive, @"-C", folder]];
    [task launch];
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        return fail(error, BTWineStoreErrorUnpack, [NSString stringWithFormat:
            NSLocalizedString(@"The archive \"%@\" could not be unpacked.", @"Error with a file name"),
            [archive lastPathComponent]]);
    }
    return YES;
}

- (BOOL)unpackPart:(NSDictionary *)part archive:(NSString *)archive below:(NSString *)work error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *unpacked = [work stringByAppendingPathComponent:@"unpacked"];
    NSString *folder = [part objectForKey:@"Folder"];
    NSString *root = [work stringByAppendingPathComponent:@"wine"];
    BOOL isWine = [folder length] == 0;
    if (![[archive pathExtension] isEqual:@"xz"]) {
        NSString *file = [root stringByAppendingPathComponent:folder];
        return [fm createDirectoryAtPath:[file stringByDeletingLastPathComponent]
             withIntermediateDirectories:YES
                              attributes:nil
                                   error:error]
            && [fm moveItemAtPath:archive toPath:file error:error];
    }
    if (![self unpackArchive:archive intoFolder:unpacked error:error]) {
        return NO;
    }
    if (isWine) {
        /* The archive holds one folder named after the build. */
        NSArray *contents = [fm contentsOfDirectoryAtPath:unpacked error:error];
        if ([contents count] != 1) {
            return contents == nil ? NO : fail(error, BTWineStoreErrorUnpack, [NSString stringWithFormat:
                NSLocalizedString(@"The archive \"%@\" does not hold what was expected.", @"Error with a file name"),
                [archive lastPathComponent]]);
        }
        return [fm moveItemAtPath:[unpacked stringByAppendingPathComponent:[contents objectAtIndex:0]]
                           toPath:root
                            error:error];
    }
    NSString *target = [root stringByAppendingPathComponent:folder];
    return [fm createDirectoryAtPath:[target stringByDeletingLastPathComponent]
         withIntermediateDirectories:YES
                          attributes:nil
                               error:error]
        && [fm moveItemAtPath:unpacked toPath:target error:error];
}

- (BOOL)installParts:(NSArray *)parts progress:(BTStoreProgress)progress error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    long long total = 0;
    for (NSDictionary *part in parts) {
        total += [[part objectForKey:@"Size"] longLongValue];
    }
    NSString *work = [_directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@".installing-%d", getpid()]];
    NSString *wineParent = [[self wineDirectory] stringByDeletingLastPathComponent];
    BOOL ok = [fm createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:error]
        && [fm createDirectoryAtPath:wineParent withIntermediateDirectories:YES attributes:nil error:error];
    long long before = 0;
    for (NSDictionary *part in parts) {
        if (!ok) {
            break;
        }
        NSString *address = [part objectForKey:@"URL"];
        NSString *archive = [work stringByAppendingPathComponent:[address lastPathComponent]];
        long long size = [[part objectForKey:@"Size"] longLongValue];
        ok = [BTWineStore downloadURLString:address
                                     toPath:archive
                                     sha256:[part objectForKey:@"SHA256"]
                                       size:size
                                   progress:^BOOL(long long done, long long ofPart) {
                (void)ofPart;
                return progress == nil || progress(before + done, total);
            } error:error]
            && [self unpackPart:part archive:archive below:work error:error];
        before += size;
    }
    if (ok) {
        /* An old folder without a record is what an interrupted repair left. */
        [fm removeItemAtPath:[self recordPath] error:NULL];
        [fm removeItemAtPath:[self wineDirectory] error:NULL];
        ok = [fm moveItemAtPath:[work stringByAppendingPathComponent:@"wine"]
                         toPath:[self wineDirectory]
                          error:error]
            && [self writeRecordWithError:error];
    }
    NSError *problem = (!ok && error != NULL) ? *error : nil;
    [fm removeItemAtPath:work error:NULL];
    if (problem != nil) {
        *error = problem;
    }
    return ok;
}

@end
