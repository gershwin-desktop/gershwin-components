/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "PLImporter.h"
#import "PLPhoto.h"
#import "PLImageInfo.h"
#import "PLLibraryFolder.h"
#import "PLMainThread.h"
#import "PLCardImport.h"

@implementation PLImporter
{
    PLLibraryFolder *_folder;
    volatile BOOL _cancelled;
}

- (instancetype)initWithFolder:(PLLibraryFolder *)folder
{
    self = [super init];
    if (self) {
        _folder = folder;
        _copiesFiles = YES;
    }
    return self;
}

+ (NSString *)duplicateKeyOfPhoto:(PLPhoto *)photo
{
    return [photo duplicateKey];
}

- (BOOL)importPaths:(NSArray *)paths known:(NSSet *)known
{
    if (_importing) {
        return NO;
    }
    _importing = YES;
    _cancelled = NO;
    NSDictionary *job = @{@"paths": [paths copy], @"known": [known copy] ?: [NSSet set],
                          @"copies": @(_copiesFiles), @"verifies": @(_verifiesCopies)};
    [NSThread detachNewThreadSelector:@selector(run:) toTarget:self withObject:job];
    return YES;
}

- (void)cancel
{
    _cancelled = YES;
}

/// A photo for the file at PATH, its original copied into the library
/// when COPIES; nil if it cannot be read.
- (PLPhoto *)photoForFile:(NSString *)path copies:(BOOL)copies verifies:(BOOL)verifies date:(NSDate *)date
                    known:(NSSet *)known duplicate:(BOOL *)duplicate unverified:(BOOL *)unverified
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attributes = [fm attributesOfItemAtPath:path error:NULL];
    PLImageInfo *info = [PLImageInfo infoWithContentsOfFile:path];
    if (attributes == nil || info.format == nil) {
        return nil;
    }
    PLPhoto *photo = [[PLPhoto alloc] init];
    photo.originalName = [path lastPathComponent];
    photo.fileSize = [attributes fileSize];
    [photo takeInfo:info];
    // Without a camera date, the file's own date is the best guess
    photo.dateTaken = photo.dateTaken ?: [attributes fileModificationDate];
    if ([known containsObject:[PLImporter duplicateKeyOfPhoto:photo]]) {
        *duplicate = YES;
        return nil;
    }
    if (photo.width <= 0 || photo.height <= 0) {
        // The header did not say: the picture is read to find out
        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithContentsOfFile:path];
        if (![rep isKindOfClass:[NSBitmapImageRep class]] || [rep pixelsWide] <= 0) {
            return nil;
        }
        photo.width = [rep pixelsWide];
        photo.height = [rep pixelsHigh];
    }
    NSString *libraryPath = [[_folder.path stringByStandardizingPath] stringByAppendingString:@"/"];
    BOOL inside = [[path stringByStandardizingPath] hasPrefix:libraryPath];
    if (copies && !inside) {
        NSString *relative = [_folder relativePathForImportOf:[path lastPathComponent] date:date];
        NSString *target = [_folder.path stringByAppendingPathComponent:relative];
        [fm createDirectoryAtPath:[target stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                       attributes:nil error:NULL];
        if (![fm copyItemAtPath:path toPath:target error:NULL]) {
            return nil;
        }
        if (verifies && ![PLCopyCheck copyAtPath:target matchesOriginal:path]) {
            // Only the bad copy goes; the original is never touched
            [fm removeItemAtPath:target error:NULL];
            *unverified = YES;
            return nil;
        }
        photo.path = relative;
        photo.referenced = NO;
    } else if (inside) {
        photo.path = [[path stringByStandardizingPath] substringFromIndex:[libraryPath length]];
        photo.referenced = NO;
    } else {
        photo.path = [path stringByStandardizingPath];
        photo.referenced = YES;
    }
    return photo;
}

- (void)run:(NSDictionary *)job
{
    @autoreleasepool {
        NSArray *files = [PLLibraryFolder pictureFilesAtPaths:job[@"paths"]];
        NSMutableSet *known = [job[@"known"] mutableCopy];
        BOOL copies = [job[@"copies"] boolValue];
        BOOL verifies = [job[@"verifies"] boolValue];
        NSMutableArray *unverifiedPaths = [NSMutableArray array];
        NSDate *date = [NSDate date];
        NSMutableArray *photos = [NSMutableArray array];
        NSMutableArray *failed = [NSMutableArray array];
        NSUInteger skipped = 0;
        NSUInteger total = [files count];
        NSUInteger done = 0;
        __weak PLImporter *weakSelf = self;
        for (NSString *path in files) {
            if (_cancelled) {
                break;
            }
            @autoreleasepool {
                BOOL duplicate = NO;
                BOOL unverified = NO;
                PLPhoto *p = [self photoForFile:path copies:copies verifies:verifies date:date known:known
                                      duplicate:&duplicate unverified:&unverified];
                if (p) {
                    [photos addObject:p];
                    // The same picture twice in one import comes in once
                    [known addObject:[PLImporter duplicateKeyOfPhoto:p]];
                } else if (duplicate) {
                    skipped++;
                } else {
                    [failed addObject:path];
                    if (unverified) {
                        [unverifiedPaths addObject:path];
                    }
                }
            }
            done++;
            NSUInteger now = done;
            PLOnMainThread(^{
                PLImporter *importer = weakSelf;
                [importer.delegate importer:importer didImport:now of:total];
            });
        }
        PLOnMainThread(^{
            PLImporter *importer = weakSelf;
            if (importer == nil) {
                return;
            }
            importer->_importing = NO;
            importer->_unverifiedPaths = [unverifiedPaths copy];
            [importer.delegate importer:importer didFinishWithPhotos:photos skipped:skipped failed:failed];
        });
    }
}

@end
