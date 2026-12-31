/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUUpdater.h"
#import "AUAppImage.h"
#import "AUError.h"
#import "AUInstaller.h"
#import "AUUpdateSource.h"
#import "AUZsyncHeader.h"
#include <errno.h>
#include <stdlib.h>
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
    AUInstaller *_installer;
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

- (void)sayStage:(NSString *)stage
{
    if ([stage isEqualToString:@"reading"]) {
        [self say:NSLocalizedString(@"Looking for parts to reuse...", @"")];
    } else if ([stage isEqualToString:@"downloading"]) {
        [self say:NSLocalizedString(@"Downloading...", @"")];
    } else if ([stage isEqualToString:@"verifying"]) {
        [self say:NSLocalizedString(@"Verifying...", @"")];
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

    [self say:NSLocalizedString(@"Checking for updates...", @"")];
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
                NSLocalizedString(@"The details of the update could not be read.", @""),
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
            NSLocalizedString(@"The publisher doesn’t specify where to download the update "
                              @"from.", @""),
            NSLocalizedString(@"It only names a file next to itself on the publisher's server. "
                              @"Download the new version from there.", @""))];
    }

    NSString *target = [directory stringByAppendingPathComponent:[header filename]];
    NSString *seed = [_request seedPath];
    NSFileManager *fm = [NSFileManager defaultManager];

    /* The same file is not read twice. */
    NSArray *candidates = seed == nil || [seed isEqualToString:target]
        ? @[ target ] : @[ target, seed ];
    for (NSString *candidate in candidates) {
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

    BOOL needsRoot = ![AUInstaller canReplaceFileAtPath:target];
    /* No password makes a disk writable that is not. */
    if (needsRoot && access([directory fileSystemRepresentation], W_OK) != 0 && errno == EROFS) {
        return [self failWith:AUMakeError(
            AUErrorNotWritable,
            [NSString stringWithFormat:NSLocalizedString(@"You cannot change the folder “%@”.", @""),
                                       [directory lastPathComponent]],
            NSLocalizedString(@"Move the application to a folder of your own, such as "
                              @"Applications in your home folder, and try again.", @""))];
    }
    if (![self folder:directory hasRoomFor:[header length]]) {
        return AUOutcomeFailed;
    }

    /* A new file is private to the user; an application has to run. */
    mode_t mode = 0644;
    struct stat info;
    if (seed != nil && stat([seed fileSystemRepresentation], &info) == 0) {
        mode = info.st_mode & 07777;
    }
    if ([[[target pathExtension] lowercaseString] isEqualToString:@"appimage"]) {
        mode |= S_IXUSR | S_IXGRP | S_IXOTH;
    }

    /* Built in a folder of the user when root has to put it in place, so that
       nothing from the network is handled as root. */
    NSString *staging = nil;
    if (needsRoot) {
        staging = [self stagingFolderForLength:[header length]];
        if (staging == nil) {
            return AUOutcomeFailed;
        }
        [self say:NSLocalizedString(@"Waiting for permission...", @"")];
        _installer = [[AUInstaller alloc] initWithHelper:_helper
                                                    path:target
                                            previousName:[seed lastPathComponent]
                                                  length:[header length]
                                                    mode:mode];
        [_installer setLog:_log];
        if (![_installer requestPermission:&error]) {
            [fm removeItemAtPath:staging error:NULL];
            return [self failWith:error];
        }
    }

    NSString *controlFile = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"AppImageUpdate-%@.zsync",
                                   [[NSProcessInfo processInfo] globallyUniqueString]]];
    if (![control writeToFile:controlFile atomically:NO]) {
        [self discardStaging:staging];
        return [self failWith:AUMakeError(
            AUErrorNotWritable,
            NSLocalizedString(@"A temporary file could not be written.", @""),
            NSLocalizedString(@"Check the free space on the disk.", @""))];
    }

    BOOL targetExisted = [fm fileExistsAtPath:target];
    NSString *result = [_helper updateWithControlFile:controlFile
                                            URLString:url
                                            directory:staging != nil ? staging : directory
                                                 seed:seed
                                                stage:^(NSString *stage) {
                                                    [self sayStage:stage];
                                                }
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
        [self discardStaging:staging];
        return [self failWith:error];
    }

    if (staging != nil) {
        [self say:NSLocalizedString(@"Installing...", @"")];
        BOOL installed = [_installer installFile:result error:&error];
        [fm removeItemAtPath:staging error:NULL];
        if (!installed) {
            _installer = nil;
            return [self failWith:error];
        }
        result = target;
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
    if (_installer == nil) {
        chmod([result fileSystemRepresentation], mode);
    }

    AUOutcome outcome = [self judge:old];
    if (outcome == AUOutcomeUpdated) {
        /* Nothing is left to ask the user, so nothing can be reverted. */
        [_installer close];
        _installer = nil;
    }
    return outcome;
}

/* NO also sets the error. */
- (BOOL)folder:(NSString *)folder hasRoomFor:(long long)length
{
    struct statvfs volume;
    if (statvfs([folder fileSystemRepresentation], &volume) != 0
        || (unsigned long long)volume.f_bavail * volume.f_frsize >= (unsigned long long)length) {
        return YES;
    }
    [self failWith:AUMakeError(
        AUErrorNoSpace,
        NSLocalizedString(@"There is not enough free space.", @""),
        [NSString stringWithFormat:NSLocalizedString(
             @"The new version needs %lld MB. Make room on the disk and try again.", @""),
                                   (length + 999999) / 1000000])];
    return NO;
}

/* A new private folder; nil also sets the error. Not in the temporary folder,
   which can be in memory and too small for the image of a disk. */
- (NSString *)stagingFolderForLength:(long long)length
{
    char folder[] = "/var/tmp/AppImageUpdate.XXXXXXXXXX";
    if (mkdtemp(folder) == NULL) {
        [self failWith:AUMakeError(
            AUErrorNotWritable,
            NSLocalizedString(@"A temporary file could not be written.", @""),
            NSLocalizedString(@"Check the free space on the disk.", @""))];
        return nil;
    }
    NSString *staging = [NSString stringWithUTF8String:folder];
    if (![self folder:staging hasRoomFor:length]) {
        [[NSFileManager defaultManager] removeItemAtPath:staging error:NULL];
        return nil;
    }
    return staging;
}

/* After a failure; does nothing when there is none. */
- (void)discardStaging:(NSString *)staging
{
    if (staging != nil) {
        [_installer close];
        _installer = nil;
        [[NSFileManager defaultManager] removeItemAtPath:staging error:NULL];
    }
}

- (AUOutcome)judge:(AUAppImage *)old
{
    AUAppImage *updated = [AUAppImage appImageAtPath:_resultPath];
    if ([old signature] == nil && [updated signature] == nil) {
        return AUOutcomeUpdated;
    }
    [self say:NSLocalizedString(@"Checking the signature...", @"")];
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
    if (_installer != nil) {
        BOOL reverted = [_installer revert];
        _installer = nil;
        if (!reverted) {
            return NO;
        }
    } else if (_backupPath != nil) {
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
