/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUUpdater.h"
#import "AUAppImage.h"
#import "AUError.h"
#import "AUUpdateSource.h"
#import "AUZsyncHeader.h"
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

@implementation AUUpdater
{
    AURequest *_request;
    AUHelper *_helper;
    NSString *_resultPath;
    NSString *_previousPath;
    NSString *_backupPath;
    NSError *_error;
    void (^_statusChanged)(NSString *);
    void (^_progressChanged)(double, long long);
    void (^_log)(NSString *);
}

@synthesize resultPath = _resultPath;
@synthesize previousPath = _previousPath;
@synthesize error = _error;
@synthesize statusChanged = _statusChanged;
@synthesize progressChanged = _progressChanged;
@synthesize log = _log;

- (instancetype)initWithRequest:(AURequest *)request helper:(AUHelper *)helper
{
    self = [super init];
    if (self) {
        _request = request;
        _helper = helper;
    }
    return self;
}

- (void)cancel
{
    [_helper cancel];
}

- (void)say:(NSString *)status
{
    if (_statusChanged != nil) {
        _statusChanged(status);
    }
}

- (AUOutcome)failWith:(NSError *)error
{
    _error = error;
    return AUOutcomeFailed;
}

- (AUOutcome)update
{
    NSError *error = nil;
    NSString *directory = [_request directory];

    [self say:NSLocalizedString(@"Checking for updates…", @"")];
    AUAppImage *old = [_request seedPath] != nil
        ? [AUAppImage appImageAtPath:[_request seedPath]] : nil;

    /* A signed application needs gpg for its update too; better to say so
       before a download. */
    if ([old signature] != nil && [AUSignature gpgPath] == nil) {
        [AUSignature signatureOfAppImage:old atPath:[_request seedPath] helper:_helper
                                   error:&error];
        return [self failWith:error];
    }

    NSData *control = nil;
    NSString *controlURL = nil;
    if ([_request zsyncPath] != nil) {
        control = [NSData dataWithContentsOfFile:[_request zsyncPath]];
        if (control == nil) {
            return [self failWith:AUMakeError(
                AUErrorNotFound,
                NSLocalizedString(@"The .zsync file could not be read.", @""),
                NSLocalizedString(@"Check its permissions.", @""))];
        }
    } else {
        AUHelper *helper = _helper;
        AUFetch fetch = ^(NSString *url, NSError **why) {
            return [helper fetchURLString:url error:why];
        };
        controlURL = [AUUpdateSource zsyncURLForUpdateInformation:[_request updateInformation]
                                                            fetch:fetch
                                                            error:&error];
        control = controlURL != nil ? [_helper fetchURLString:controlURL error:&error] : nil;
        if (control == nil) {
            return [self failWith:error];
        }
    }

    AUZsyncHeader *header = [AUZsyncHeader headerWithData:control error:&error];
    if (header == nil) {
        return [self failWith:error];
    }

    NSString *url = [header URLString];
    if (![url containsString:@"://"]) {
        url = controlURL != nil
            ? [[NSURL URLWithString:url relativeToURL:[NSURL URLWithString:controlURL]] absoluteString]
            : nil;
    }
    if (url == nil || (![url hasPrefix:@"http://"] && ![url hasPrefix:@"https://"])) {
        return [self failWith:AUMakeError(
            AUErrorBadControlFile,
            NSLocalizedString(@"The .zsync file does not say where to download from.", @""),
            NSLocalizedString(@"It only names a file next to itself on the publisher's server. "
                              @"Download the new version from there.", @""))];
    }

    NSString *target = [directory stringByAppendingPathComponent:[header filename]];
    NSString *seed = [_request seedPath];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *candidate in [NSArray arrayWithObjects:target, seed, nil]) {
        NSDictionary *attributes = [fm fileAttributesAtPath:candidate traverseLink:YES];
        if ([attributes fileSize] != (unsigned long long)[header length]) {
            continue;
        }
        NSString *digest = [_helper sha1OfFile:candidate error:&error];
        if (digest == nil) {
            return [self failWith:error];
        }
        if ([digest isEqualToString:[header sha1]]) {
            _resultPath = candidate;
            return AUOutcomeUpToDate;
        }
    }

    if (access([directory fileSystemRepresentation], W_OK) != 0) {
        return [self failWith:AUMakeError(
            AUErrorNotWritable,
            [NSString stringWithFormat:NSLocalizedString(@"You cannot change the folder “%@”.", @""),
                                       [directory lastPathComponent]],
            NSLocalizedString(@"Move the application to a folder of your own, such as "
                              @"Applications in your home folder, and try again.", @""))];
    }
    struct statvfs volume;
    if (statvfs([directory fileSystemRepresentation], &volume) == 0
        && (unsigned long long)volume.f_bavail * volume.f_frsize
               < (unsigned long long)[header length]) {
        return [self failWith:AUMakeError(
            AUErrorNoSpace,
            NSLocalizedString(@"There is not enough free space.", @""),
            [NSString stringWithFormat:NSLocalizedString(
                 @"The new version needs %lld MB. Make room on the disk and try again.", @""),
                                       ([header length] + 999999) / 1000000])];
    }

    NSString *controlFile = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"AppImageUpdate-%@.zsync",
                                   [[NSProcessInfo processInfo] globallyUniqueString]]];
    if (![control writeToFile:controlFile atomically:NO]) {
        return [self failWith:AUMakeError(
            AUErrorNotWritable,
            NSLocalizedString(@"A temporary file could not be written.", @""),
            NSLocalizedString(@"Check the free space on the disk.", @""))];
    }

    [self say:NSLocalizedString(@"Downloading…", @"")];
    BOOL targetExisted = [fm fileExistsAtPath:target];
    mode_t mode = 0;
    struct stat info;
    if (seed != nil && stat([seed fileSystemRepresentation], &info) == 0) {
        mode = info.st_mode & 07777;
    }

    NSString *result = [_helper updateWithControlFile:controlFile
                                            URLString:url
                                            directory:directory
                                                 seed:seed
                                             progress:_progressChanged != nil
                                                 ? _progressChanged
                                                 : ^(double f, long long l) {}
                                                  log:_log != nil ? _log : ^(NSString *line) {}
                                                error:&error];
    [fm removeItemAtPath:controlFile error:NULL];
    if (result == nil) {
        /* A failed download keeps what it has for the next try; a stopped
           one leaves nothing behind. */
        if ([error code] == AUErrorCanceled) {
            [fm removeItemAtPath:[target stringByAppendingString:@".part"] error:NULL];
        }
        return [self failWith:error];
    }

    _resultPath = result;
    /* zsync2 keeps the replaced file as .zs-old; a new name leaves the old
       file where it was. */
    if (targetExisted) {
        _backupPath = [result stringByAppendingString:@".zs-old"];
        _previousPath = _backupPath;
    } else if (seed != nil) {
        _previousPath = seed;
    }
    /* A new file is private to the user; an application has to run. */
    if (mode == 0) {
        mode = 0644;
    }
    if ([[[result pathExtension] lowercaseString] isEqualToString:@"appimage"]) {
        mode |= S_IXUSR | S_IXGRP | S_IXOTH;
    }
    chmod([result fileSystemRepresentation], mode);

    return [self judge:old];
}

- (AUOutcome)judge:(AUAppImage *)old
{
    AUAppImage *updated = [AUAppImage appImageAtPath:_resultPath];
    if ([old signature] == nil && [updated signature] == nil) {
        return AUOutcomeUpdated;
    }
    [self say:NSLocalizedString(@"Checking the signature…", @"")];
    NSError *error = nil;
    NSString *oldPath = _previousPath;
    AUSignature *before = old != nil && oldPath != nil
        ? [AUSignature signatureOfAppImage:old atPath:oldPath helper:_helper error:&error]
        : [AUSignature signatureWithState:AUSignatureAbsent fingerprint:nil];
    AUSignature *after = before != nil
        ? [AUSignature signatureOfAppImage:updated atPath:_resultPath helper:_helper error:&error]
        : nil;
    if (after == nil) {
        [self revert];
        return [self failWith:error];
    }
    switch ([AUSignature verdictForOld:before new:after]) {
    case AUSignatureAccept:
        return AUOutcomeUpdated;
    case AUSignatureLost:
        return AUOutcomeUpdatedUnsigned;
    case AUSignatureKeyChanged:
        return AUOutcomeUpdatedOtherKey;
    case AUSignatureReject:
        break;
    }
    [self revert];
    return [self failWith:AUMakeError(
        AUErrorSignature,
        NSLocalizedString(@"The new version has a bad signature.", @""),
        NSLocalizedString(@"The download may have been tampered with. It was removed and your "
                          @"current version was kept.", @""))];
}

- (BOOL)revert
{
    if (_resultPath == nil) {
        return YES;
    }
    if (_backupPath != nil) {
        /* The backup takes the new file's place. */
        if (rename([_backupPath fileSystemRepresentation],
                   [_resultPath fileSystemRepresentation]) != 0) {
            return NO;
        }
    } else if (![[NSFileManager defaultManager] removeItemAtPath:_resultPath error:NULL]) {
        /* The previous version is still under its own name. */
        return NO;
    }
    _resultPath = nil;
    _backupPath = nil;
    _previousPath = nil;
    return YES;
}

@end
