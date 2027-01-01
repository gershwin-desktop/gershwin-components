/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWineStore.h"
#import "BTLog.h"
#import "BTBundleKeys.h"
#import "BTFolderLock.h"
#import "BTLayeredStore.h"
#import "BTPrefix.h"
#import "BWToolPath.h"

#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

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

/*
 * Unpacks parts on a thread of its own while the next ones are downloaded.
 * One thread and the order of the list, because a later part may replace
 * files of an earlier one.
 */
@interface BTPartUnpacker : NSObject
{
    BTWineStore *_store;
    NSString *_folder;
    NSString *_work;
    BTLog *_log;
    NSCondition *_condition;
    NSMutableArray *_waiting;
    NSError *_error;
    BOOL _failed;
    BOOL _closed;
    BOOL _ended;
}

- (id)initWithStore:(BTWineStore *)store folder:(NSString *)folder workFolder:(NSString *)work;
- (void)addPart:(NSDictionary *)part archive:(NSString *)archive;
- (BOOL)hasFailed;
/** Forgets the parts that wait; YES if unpacking had failed before. */
- (BOOL)abort;
/** No part comes after this; YES once the thread is done. */
- (BOOL)finishWithin:(NSTimeInterval)seconds;
- (NSError *)error;

@end

@implementation BTPartUnpacker

- (id)initWithStore:(BTWineStore *)store folder:(NSString *)folder workFolder:(NSString *)work
{
    self = [super init];
    if (self != nil) {
        _store = [store retain];
        _folder = [folder copy];
        _work = [work copy];
        /* Logs belong to threads, and what tar says belongs in this one. */
        _log = [[BTLog current] retain];
        _condition = [[NSCondition alloc] init];
        _waiting = [[NSMutableArray alloc] init];
        [NSThread detachNewThreadSelector:@selector(unpack) toTarget:self withObject:nil];
    }
    return self;
}

- (void)dealloc
{
    [_store release];
    [_folder release];
    [_work release];
    [_log release];
    [_condition release];
    [_waiting release];
    [_error release];
    [super dealloc];
}

- (void)unpack
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [_log useOnThisThread];
    for (;;) {
        [_condition lock];
        while ([_waiting count] == 0 && !_closed) {
            [_condition wait];
        }
        NSArray *next = [_waiting count] > 0 ? [[_waiting objectAtIndex:0] retain] : nil;
        if (next != nil) {
            [_waiting removeObjectAtIndex:0];
        }
        [_condition unlock];
        if (next == nil) {
            break;
        }
        NSAutoreleasePool *each = [[NSAutoreleasePool alloc] init];
        NSError *problem = nil;
        if (![_store addPart:[next objectAtIndex:0] archive:[next objectAtIndex:1] toFolder:_folder
                  workFolder:_work error:&problem]) {
            [_condition lock];
            _failed = YES;
            _error = [problem retain];
            _closed = YES;
            [_waiting removeAllObjects];
            [_condition unlock];
        }
        [each drain];
        [next release];
    }
    [_log end];
    [_condition lock];
    _ended = YES;
    [_condition broadcast];
    [_condition unlock];
    [pool drain];
}

- (void)addPart:(NSDictionary *)part archive:(NSString *)archive
{
    [_condition lock];
    if (!_closed) {
        [_waiting addObject:@[part, archive]];
        [_condition signal];
    }
    [_condition unlock];
}

- (BOOL)hasFailed
{
    [_condition lock];
    BOOL failed = _failed;
    [_condition unlock];
    return failed;
}

- (BOOL)abort
{
    [_condition lock];
    BOOL failed = _failed;
    _closed = YES;
    [_waiting removeAllObjects];
    [_condition signal];
    [_condition unlock];
    return failed;
}

- (BOOL)finishWithin:(NSTimeInterval)seconds
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    [_condition lock];
    _closed = YES;
    [_condition broadcast];
    while (!_ended && [_condition waitUntilDate:until]) {
    }
    BOOL ended = _ended;
    [_condition unlock];
    return ended;
}

- (NSError *)error
{
    [_condition lock];
    NSError *error = [[_error retain] autorelease];
    [_condition unlock];
    return error;
}

@end

@implementation BTWineStore

@synthesize version = _version;
@synthesize sourceFolders = _sourceFolders;

/* As the system names it, without links. Wine finds its own files that way,
 * and the loader of the layers would take them for others of the computer.
 * The part that does not exist yet is kept as it is. */
static NSString *withoutLinks(NSString *path)
{
    char *real = realpath([path fileSystemRepresentation], NULL);
    if (real != NULL) {
        NSString *result = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:real
                                                                                       length:strlen(real)];
        free(real);
        return result;
    }
    NSString *parent = [path stringByDeletingLastPathComponent];
    return [parent isEqualToString:path] ? path
        : [withoutLinks(parent) stringByAppendingPathComponent:[path lastPathComponent]];
}

static NSString *directoryInDomain(NSSearchPathDomainMask domain)
{
    return withoutLinks([[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, domain, YES)
        objectAtIndex:0] stringByAppendingPathComponent:@"Bottler"]);
}

+ (NSString *)defaultDirectory
{
    return directoryInDomain(NSUserDomainMask);
}

+ (NSString *)systemDirectory
{
    return directoryInDomain(NSLocalDomainMask);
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
    [_sourceFolders release];
    [super dealloc];
}

- (NSString *)wineDirectory
{
    return [[_directory stringByAppendingPathComponent:@"Wine"] stringByAppendingPathComponent:_version];
}

- (NSString *)installedFolder
{
    return [self wineDirectory];
}

- (NSString *)recordedFolder
{
    return [self wineDirectory];
}

- (NSString *)wineFolderInFolder:(NSString *)folder
{
    return folder;
}

- (NSString *)recordPath
{
    return [[self recordedFolder] stringByAppendingPathExtension:@"files"];
}

- (BOOL)isInstalled
{
    return [[NSFileManager defaultManager] fileExistsAtPath:[self recordPath]];
}

- (BOOL)isReady
{
    return [self isInstalled] && [[self changedFiles] count] == 0;
}

- (BOOL)isOutdated
{
    return NO;
}

- (BOOL)isSystemwide
{
    return NO;
}

- (void)installWithAdministrator:(BTAdministrator *)administrator
{
    (void)administrator;
}

#pragma mark - Sources

- (NSString *)sourceNamed:(NSString *)name version:(NSString *)version
{
    for (NSString *folder in _sourceFolders) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        if ([[[NSDictionary dictionaryWithContentsOfFile:path] objectForKey:@"Version"] isEqual:version]) {
            return path;
        }
    }
    return nil;
}

- (NSArray *)partsFromSourceNamed:(NSString *)name version:(NSString *)version key:(NSString *)key
                            error:(NSError **)error
{
    NSArray *parts = [[NSDictionary dictionaryWithContentsOfFile:[self sourceNamed:name version:version]] objectForKey:key];
    if (parts == nil) {
        fail(error, BTWineStoreErrorUnknownVersion, [NSString stringWithFormat:NSLocalizedString(
            @"Version %@ of the software needed for Windows programs is not installed, and nothing says where to get it.",
            @"Error with a version"), version]);
    }
    return parts;
}

- (NSArray *)partsWithError:(NSError **)error
{
    return [self partsFromSourceNamed:@"Wine.plist" version:_version key:@"Parts" error:error];
}

- (NSArray *)sources
{
    NSString *wine = [self sourceNamed:@"Wine.plist" version:_version];
    return wine == nil ? @[] : @[wine];
}

- (BOOL)copySourcesIntoFolder:(NSString *)folder error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *source in [self sources]) {
        if (![fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:error]
            || ![fm copyItemAtPath:source toPath:[folder stringByAppendingPathComponent:[source lastPathComponent]]
                             error:error]) {
            return NO;
        }
    }
    return YES;
}

#pragma mark - Record

- (BOOL)writeRecordWithError:(NSError **)error
{
    return [self recordFolder:[self recordedFolder] inFile:[self recordPath] error:error];
}

- (BOOL)recordFolder:(NSString *)root inFile:(NSString *)path error:(NSError **)error
{
    char *roots[] = { (char *)[root fileSystemRepresentation], NULL };
    size_t rootLength = strlen(roots[0]);
    NSString *partial = [path stringByAppendingPathExtension:@"new"];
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
    if (ok && rename([partial fileSystemRepresentation], [path fileSystemRepresentation]) != 0) {
        code = errno;
        ok = NO;
    }
    if (!ok) {
        unlink([partial fileSystemRepresentation]);
        return fail(error, BTWineStoreErrorFile, [NSString stringWithFormat:
            NSLocalizedString(@"The software needed for Windows programs could not be recorded: %s.", @"Error with the reason"),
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
    NSString *root = [self recordedFolder];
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

#pragma mark - Applications

- (BTPrefix *)freshPrefixInDirectory:(NSString *)directory error:(NSError **)error
{
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:directory wineDirectory:[self wineDirectory]] autorelease];
    return [prefix createWithError:error] ? prefix : nil;
}

- (NSDictionary *)infoForNewApplication
{
    return @{ BTWineVersionKey: _version };
}

+ (BTWineStore *)storeForApplicationInfo:(NSDictionary *)info
{
    NSString *version = [info objectForKey:BTWineVersionKey];
    NSString *libraries = [info objectForKey:BTLibrariesVersionKey];
    if (version == nil) {
        return nil;
    }
    return libraries != nil
        ? [[[BTLayeredStore alloc] initWithDirectory:[self defaultDirectory] systemDirectory:[self systemDirectory]
                                             version:version libraries:libraries] autorelease]
        : [[[BTWineStore alloc] initWithDirectory:[self defaultDirectory] version:version] autorelease];
}

- (BTPrefix *)prefixInResources:(NSString *)resources info:(NSDictionary *)info error:(NSError **)error
{
    (void)info;
    (void)error;
    return [[[BTPrefix alloc] initWithDirectory:[resources stringByAppendingPathComponent:BTWindowsFolderName]
                                  wineDirectory:[self wineDirectory]] autorelease];
}

#pragma mark - Installation

- (BOOL)unpackArchive:(NSString *)archive files:(NSArray *)names intoFolder:(NSString *)folder error:(NSError **)error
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
    NSArray *arguments = @[@"-xJf", archive, @"-C", folder];
    if (names != nil) {
        /* More names than fit on a command line. */
        NSString *list = [archive stringByAppendingPathExtension:@"list"];
        if (![[names componentsJoinedByString:@"\n"] writeToFile:list atomically:NO
                                                        encoding:NSUTF8StringEncoding error:error]) {
            return NO;
        }
        arguments = [arguments arrayByAddingObjectsFromArray:@[@"-T", list]];
    }
    [task setArguments:arguments];
    [BTLog launch:task collectingOutput:YES];
    [task waitUntilExit];
    [BTLog ended:task];
    if ([task terminationStatus] != 0) {
        return fail(error, BTWineStoreErrorUnpack, [NSString stringWithFormat:
            NSLocalizedString(@"The archive \"%@\" could not be unpacked.", @"Error with a file name"),
            [archive lastPathComponent]]);
    }
    return YES;
}

- (BOOL)addPart:(NSDictionary *)part archive:(NSString *)archive toFolder:(NSString *)installed
      workFolder:(NSString *)work error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *unpacked = [work stringByAppendingPathComponent:@"unpacked"];
    NSString *folder = [part objectForKey:@"Folder"];
    NSString *root = [self wineFolderInFolder:installed];
    if (![[archive pathExtension] isEqual:@"xz"]) {
        NSString *file = [root stringByAppendingPathComponent:folder];
        return [fm createDirectoryAtPath:[file stringByDeletingLastPathComponent]
             withIntermediateDirectories:YES
                              attributes:nil
                                   error:error]
            && [fm moveItemAtPath:archive toPath:file error:error];
    }
    if ([folder length] > 0) {
        return [self unpackArchive:archive files:nil intoFolder:[root stringByAppendingPathComponent:folder] error:error];
    }
    if (![self unpackArchive:archive files:nil intoFolder:unpacked error:error]) {
        return NO;
    }
    /* The archive of Wine holds one folder named after the build. */
    NSArray *contents = [fm contentsOfDirectoryAtPath:unpacked error:error];
    if ([contents count] != 1) {
        return contents == nil ? NO : fail(error, BTWineStoreErrorUnpack, [NSString stringWithFormat:
            NSLocalizedString(@"The archive \"%@\" does not hold what was expected.", @"Error with a file name"),
            [archive lastPathComponent]]);
    }
    return [fm createDirectoryAtPath:[root stringByDeletingLastPathComponent]
         withIntermediateDirectories:YES
                          attributes:nil
                               error:error]
        && [fm moveItemAtPath:[unpacked stringByAppendingPathComponent:[contents objectAtIndex:0]]
                       toPath:root
                        error:error];
}

- (BOOL)completeFolder:(NSString *)folder error:(NSError **)error
{
    (void)folder;
    (void)error;
    return YES;
}

- (BOOL)placeFolder:(NSString *)folder error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    /* An old folder without a record is what an interrupted repair left. */
    [fm removeItemAtPath:[self recordPath] error:NULL];
    [fm removeItemAtPath:[self installedFolder] error:NULL];
    return [fm createDirectoryAtPath:[[self installedFolder] stringByDeletingLastPathComponent]
         withIntermediateDirectories:YES attributes:nil error:error]
        && [fm moveItemAtPath:folder toPath:[self installedFolder] error:error]
        && [self writeRecordWithError:error];
}

- (BOOL)prepareWithError:(NSError **)error
{
    (void)error;
    return YES;
}

- (BOOL)installParts:(NSArray *)parts progress:(BTDownloadProgress)progress error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    long long total = 0;
    BTFolderLock *lock = [BTFolderLock lockForFolder:_directory keepWaiting:^BOOL {
        return progress == nil || progress(0, 0);
    } error:error];
    if (lock == nil) {
        return NO;
    }
    /* Another one was faster. */
    if ([self isInstalled] && [[self changedFiles] count] == 0) {
        [lock unlock];
        return YES;
    }
    for (NSDictionary *part in parts) {
        total += [[part objectForKey:@"Size"] longLongValue];
    }
    NSString *work = [_directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@".installing-%d", getpid()]];
    NSString *folder = [work stringByAppendingPathComponent:@"complete"];
    BOOL ok = [fm createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:error];
    BTPartUnpacker *unpacker = ok
        ? [[[BTPartUnpacker alloc] initWithStore:self folder:folder workFolder:work] autorelease] : nil;
    long long before = 0;
    NSUInteger number = 0;
    for (NSDictionary *part in parts) {
        if (!ok || [unpacker hasFailed]) {
            break;
        }
        NSString *address = [part objectForKey:@"URL"];
        /* A folder each: two parts of one name must not meet while the first
           is still being unpacked. */
        NSString *archive = [[work stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%lu", (unsigned long)number++]]
            stringByAppendingPathComponent:[address lastPathComponent]];
        long long size = [[part objectForKey:@"Size"] longLongValue];
        ok = [BTDownload downloadURLString:address
                                    toPath:archive
                                    sha256:[part objectForKey:@"SHA256"]
                                      size:size
                                  progress:^BOOL(long long done, long long ofPart) {
                (void)ofPart;
                return ![unpacker hasFailed] && (progress == nil || progress(before + done, total));
            } error:error];
        if (ok) {
            [unpacker addPart:part archive:archive];
        }
        before += size;
    }
    /* The first failure is the one to tell: a download that unpacking stopped
       has only its own, later one. */
    BOOL unpackingFailed = !ok && [unpacker abort];
    while (unpacker != nil && ![unpacker finishWithin:0.1]) {
        if (ok && progress != nil && !progress(total, total)) {
            ok = NO;
            unpackingFailed = [unpacker abort];
            if (error != NULL) {
                *error = [NSError errorWithDomain:BTDownloadErrorDomain code:BTDownloadErrorCanceled userInfo:
                    @{ NSLocalizedDescriptionKey: NSLocalizedString(@"The download was stopped.", @"Error") }];
            }
        }
    }
    if (unpackingFailed || (ok && [unpacker hasFailed])) {
        ok = NO;
        if (error != NULL) {
            *error = [unpacker error];
        }
    }
    ok = ok && [self completeFolder:folder error:error] && [self placeFolder:folder error:error];
    NSError *problem = (!ok && error != NULL) ? *error : nil;
    [fm removeItemAtPath:work error:NULL];
    [lock unlock];
    if (problem != nil) {
        *error = problem;
    }
    return ok;
}

@end
