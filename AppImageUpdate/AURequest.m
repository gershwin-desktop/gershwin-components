/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AURequest.h"
#import "AUAppImage.h"
#import "AUError.h"
#import "AUZsyncHeader.h"

@implementation AURequest
{
    NSString *_path;
    NSString *_targetPath;
    NSString *_directory;
    NSString *_seedPath;
    NSString *_zsyncPath;
    NSString *_updateInformation;
}

@synthesize path = _path;
@synthesize targetPath = _targetPath;
@synthesize directory = _directory;
@synthesize seedPath = _seedPath;
@synthesize zsyncPath = _zsyncPath;
@synthesize updateInformation = _updateInformation;

static NSError *fail(NSError **error, AUErrorCode code, NSString *title, NSString *explanation)
{
    NSError *made = AUMakeError(code, title, explanation);
    if (error != NULL) {
        *error = made;
    }
    return made;
}

static AUZsyncHeader *headerOfFile(NSString *path)
{
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data != nil ? [AUZsyncHeader headerWithData:data error:NULL] : nil;
}

/* The control file beside the file: name.zsync, or any that names it. */
+ (NSString *)zsyncFileFor:(NSString *)path
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *beside = [path stringByAppendingPathExtension:@"zsync"];
    if ([fm fileExistsAtPath:beside]) {
        return beside;
    }
    NSString *directory = [path stringByDeletingLastPathComponent];
    NSString *name = [path lastPathComponent];
    for (NSString *entry in [fm contentsOfDirectoryAtPath:directory error:NULL]) {
        if ([[[entry pathExtension] lowercaseString] isEqualToString:@"zsync"]) {
            NSString *other = [directory stringByAppendingPathComponent:entry];
            if ([[headerOfFile(other) filename] isEqualToString:name]) {
                return other;
            }
        }
    }
    return nil;
}

+ (NSArray *)chosenFileTypes
{
    return @[ @"AppImage", @"appimage", @"iso", @"ISO", @"zsync" ];
}

+ (instancetype)requestForPath:(NSString *)path error:(NSError **)error
{
    NSString *name = [path lastPathComponent];
    BOOL isFolder = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder]) {
        fail(error, AUErrorNotFound,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be found.", @""), name],
             NSLocalizedString(@"It may have been moved or deleted.", @""));
        return nil;
    }
    NSString *extension = [[path pathExtension] lowercaseString];
    if ([extension isEqualToString:@"zs-old"] || [extension isEqualToString:@"part"]) {
        fail(error, AUErrorNotUpdatable,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” cannot be updated.", @""), name],
             NSLocalizedString(@"It is an old file that an earlier update kept. Choose the new "
                               @"file instead.", @""));
        return nil;
    }
    if (isFolder) {
        fail(error, AUErrorNotUpdatable,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” cannot be updated.", @""), name],
             NSLocalizedString(@"Choose an AppImage, an ISO image or a .zsync file.", @""));
        return nil;
    }

    AURequest *request = [[self alloc] init];
    request->_path = [path copy];
    request->_directory = [path stringByDeletingLastPathComponent];

    if ([extension isEqualToString:@"zsync"]) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        AUZsyncHeader *header = data != nil ? [AUZsyncHeader headerWithData:data error:error] : nil;
        if (header == nil) {
            return nil;
        }
        NSString *target = [request->_directory stringByAppendingPathComponent:[header filename]];
        if ([[NSFileManager defaultManager] fileExistsAtPath:target]) {
            request->_seedPath = target;
        }
        request->_targetPath = target;
        request->_zsyncPath = [path copy];
        /* A relative URL means nothing without knowing where the control
           file came from; the AppImage may say. */
        if (![[header URLString] containsString:@"://"]) {
            AUAppImage *image = request->_seedPath != nil
                ? [AUAppImage appImageAtPath:request->_seedPath] : nil;
            if ([image updateInformation] != nil) {
                request->_zsyncPath = nil;
                request->_updateInformation = [image updateInformation];
            }
        }
        return request;
    }

    AUAppImage *image = [AUAppImage appImageAtPath:path];
    request->_seedPath = [path copy];
    request->_targetPath = [path copy];
    if ([image updateInformation] != nil) {
        request->_updateInformation = [image updateInformation];
        return request;
    }
    request->_zsyncPath = [self zsyncFileFor:path];
    if (request->_zsyncPath != nil) {
        return request;
    }
    if (image != nil) {
        fail(error, AUErrorNoUpdateInformation,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” cannot be updated.", @""), name],
             NSLocalizedString(@"It contains no information about where to download updates "
                               @"from. Download the latest version from its publisher.", @""));
    } else if ([extension isEqualToString:@"appimage"]) {
        fail(error, AUErrorNotUpdatable,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” cannot be updated.", @""), name],
             NSLocalizedString(@"It is damaged or incomplete. Download it again from its "
                               @"publisher.", @""));
    } else {
        fail(error, AUErrorNotUpdatable,
             [NSString stringWithFormat:NSLocalizedString(@"“%@” cannot be updated.", @""), name],
             NSLocalizedString(@"It is not an AppImage or ISO image that specifies where to "
                               @"download updates from, and there is no .zsync file for it in the "
                               @"same folder.", @""));
    }
    return nil;
}

+ (NSString *)displayNameOfFile:(NSString *)path
{
    NSString *file = [path lastPathComponent];
    NSString *extension = [[file pathExtension] lowercaseString];
    if ([extension isEqualToString:@"appimage"] || [extension isEqualToString:@"zsync"]) {
        return [file stringByDeletingPathExtension];
    }
    return file;
}

+ (BOOL)offersToOpenFile:(NSString *)path
{
    return ![[[path pathExtension] lowercaseString] isEqualToString:@"iso"];
}

- (NSString *)displayName
{
    return [[self class] displayNameOfFile:_seedPath != nil ? _seedPath : _path];
}

@end
