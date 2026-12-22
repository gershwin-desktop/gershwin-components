/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLCardImport.h"
#import "PLLibraryFolder.h"
#import "PLImageInfo.h"
#import "PLPhoto.h"
#import "PLFormat.h"

@implementation PLCardItem

- (instancetype)init
{
    self = [super init];
    if (self) {
        _orientation = 1;
    }
    return self;
}

- (NSString *)name
{
    return [_path lastPathComponent];
}

- (BOOL)isNew
{
    return !_video && !_inLibrary;
}

@end

@implementation PLCardContents

+ (BOOL)isVideoFile:(NSString *)path
{
    static NSSet *extensions;
    if (extensions == nil) {
        extensions = [NSSet setWithObjects:@"mov", @"mp4", @"m4v", @"avi", @"mts", @"m2ts", @"3gp", @"mpg",
                                           @"mpeg", @"mkv", nil];
    }
    return [extensions containsObject:[[path pathExtension] lowercaseString]];
}

+ (NSArray *)itemsInFolder:(NSString *)dcim
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *found = [NSMutableArray array];
    NSDirectoryEnumerator *e = [fm enumeratorAtPath:dcim];
    NSString *relative;
    while ((relative = [e nextObject]) != nil) {
        BOOL folder = [[[e fileAttributes] fileType] isEqual:NSFileTypeDirectory];
        // Cameras and computers leave hidden copies and caches beside the
        // photos ("._IMG_0001.JPG", ".thumbnails"); they are not photos
        if ([[relative lastPathComponent] hasPrefix:@"."]) {
            if (folder) {
                [e skipDescendents];
            }
            continue;
        }
        if (folder) {
            continue;
        }
        BOOL video = [self isVideoFile:relative];
        if (!video && ![PLLibraryFolder isPictureFile:relative]) {
            continue;
        }
        PLCardItem *item = [[PLCardItem alloc] init];
        item.path = [dcim stringByAppendingPathComponent:relative];
        item.video = video;
        item.fileSize = (long long)[[e fileAttributes] fileSize];
        item.date = [[e fileAttributes] fileModificationDate];
        [found addObject:item];
    }
    // Folder by folder (100CANON before 101CANON), then by name, the
    // order the camera took them in
    [found sortUsingComparator:^NSComparisonResult(PLCardItem *a, PLCardItem *b) {
        NSString *fa = [a.path stringByDeletingLastPathComponent];
        NSString *fb = [b.path stringByDeletingLastPathComponent];
        // Lowercased first: the numeric search ignores the case flag
        NSComparisonResult r = [[fa lowercaseString] compare:[fb lowercaseString] options:NSNumericSearch];
        return r != NSOrderedSame ? r : [[[a name] lowercaseString] compare:[[b name] lowercaseString]
                                                                    options:NSNumericSearch];
    }];
    return found;
}

+ (void)markItems:(NSArray *)items known:(NSSet *)known
{
    for (PLCardItem *item in items) {
        if (item.video) {
            continue;
        }
        @autoreleasepool {
            // The key is made as the importer makes it, so what it would
            // skip is what is marked
            PLPhoto *photo = [[PLPhoto alloc] init];
            photo.originalName = [item name];
            photo.fileSize = item.fileSize;
            [photo takeInfo:[PLImageInfo infoWithContentsOfFile:item.path]];
            photo.dateTaken = photo.dateTaken ?: item.date;
            item.date = photo.dateTaken;
            item.width = photo.width;
            item.height = photo.height;
            item.orientation = photo.orientation;
            item.inLibrary = [known containsObject:[photo duplicateKey]];
        }
    }
}

+ (NSIndexSet *)newIndexesOfItems:(NSArray *)items
{
    NSMutableIndexSet *chosen = [NSMutableIndexSet indexSet];
    [items enumerateObjectsUsingBlock:^(PLCardItem *item, NSUInteger i, BOOL *stop) {
        if ([item isNew]) {
            [chosen addIndex:i];
        }
    }];
    return chosen;
}

+ (NSArray *)pathsOfItems:(NSArray *)items atIndexes:(NSIndexSet *)chosen
{
    NSMutableArray *paths = [NSMutableArray array];
    [chosen enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < [items count] && ![items[i] video]) {
            [paths addObject:[items[i] path]];
        }
    }];
    return paths;
}

+ (NSString *)statusLineForItems:(NSArray *)items selected:(NSUInteger)selected
{
    NSUInteger fresh = [[self newIndexesOfItems:items] count];
    NSString *count = [NSString stringWithFormat:[items count] == 1 ? NSLocalizedString(@"%@ item", nil)
                                                                    : NSLocalizedString(@"%@ items", nil),
                                                 PLGroupedNumber([items count])];
    NSString *line = [NSString stringWithFormat:NSLocalizedString(@"%@, %@ new", nil), count, PLGroupedNumber(fresh)];
    if (selected > 0) {
        line = [NSString stringWithFormat:NSLocalizedString(@"%@, %@ selected", nil), line, PLGroupedNumber(selected)];
    }
    return line;
}

@end

@implementation PLCopyCheck

+ (BOOL)checksumOfFile:(NSString *)path into:(uint64_t *)sum
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    if (file == nil) {
        return NO;
    }
    uint64_t hash = 0xcbf29ce484222325ULL;
    for (;;) {
        @autoreleasepool {
            NSData *chunk = [file readDataOfLength:1 << 20];
            NSUInteger length = [chunk length];
            if (length == 0) {
                break;
            }
            const uint8_t *bytes = [chunk bytes];
            for (NSUInteger i = 0; i < length; i++) {
                hash ^= bytes[i];
                hash *= 0x100000001b3ULL;
            }
        }
    }
    [file closeFile];
    *sum = hash;
    return YES;
}

+ (BOOL)copyAtPath:(NSString *)copy matchesOriginal:(NSString *)original
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *a = [fm attributesOfItemAtPath:copy error:NULL];
    NSDictionary *b = [fm attributesOfItemAtPath:original error:NULL];
    if (a == nil || b == nil || [a fileSize] != [b fileSize]) {
        return NO;
    }
    uint64_t sumCopy = 0;
    uint64_t sumOriginal = 0;
    if (![self checksumOfFile:copy into:&sumCopy] || ![self checksumOfFile:original into:&sumOriginal]) {
        return NO;
    }
    return sumCopy == sumOriginal;
}

@end

/// Up to eight file names, for a notice that stays readable.
static NSString *someNames(NSArray *paths)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *p in paths) {
        if ([names count] == 8) {
            [names addObject:@"..."];
            break;
        }
        [names addObject:[p lastPathComponent]];
    }
    return [names componentsJoinedByString:@", "];
}

@implementation PLCardImportResult

- (BOOL)hasProblems
{
    return [_failed count] > 0 || [_unverified count] > 0;
}

- (NSString *)title
{
    if (_imported == 0) {
        return NSLocalizedString(@"Nothing was imported", nil);
    }
    return [self hasProblems] ? NSLocalizedString(@"Some photos were not imported", nil)
                              : NSLocalizedString(@"Import complete", nil);
}

- (NSString *)message
{
    NSMutableArray *parts = [NSMutableArray array];
    if (_imported > 0) {
        [parts addObject:[NSString stringWithFormat:_imported == 1 ? NSLocalizedString(@"%@ was imported.", nil)
                                                                   : NSLocalizedString(@"%@ were imported.", nil),
                                                    PLPhotoCount(_imported)]];
    }
    if (_skipped > 0) {
        [parts addObject:[NSString stringWithFormat:_skipped == 1
                                                        ? NSLocalizedString(@"%@ already in the library was skipped.", nil)
                                                        : NSLocalizedString(@"%@ already in the library were skipped.", nil),
                                                    PLPhotoCount(_skipped)]];
    }
    NSMutableArray *paragraphs = [NSMutableArray array];
    if ([parts count] > 0) {
        [paragraphs addObject:[parts componentsJoinedByString:@" "]];
    }
    NSUInteger failed = [_failed count];
    if (failed > 0) {
        [paragraphs addObject:[NSString stringWithFormat:failed == 1 ? NSLocalizedString(@"%lu file could not be read: %@", nil)
                                                                     : NSLocalizedString(@"%lu files could not be read: %@", nil),
                                                         (unsigned long)failed, someNames(_failed)]];
    }
    NSUInteger unverified = [_unverified count];
    if (unverified > 0) {
        [paragraphs addObject:[NSString stringWithFormat:unverified == 1
                                                             ? NSLocalizedString(@"%lu copy did not match the card and was not kept: %@", nil)
                                                             : NSLocalizedString(@"%lu copies did not match the card and were not kept: %@", nil),
                                                         (unsigned long)unverified, someNames(_unverified)]];
    }
    if (_videos > 0) {
        [paragraphs addObject:[NSString stringWithFormat:_videos == 1
                                                             ? NSLocalizedString(@"%lu video was left on the card; the library keeps photos only.", nil)
                                                             : NSLocalizedString(@"%lu videos were left on the card; the library keeps photos only.", nil),
                                                         (unsigned long)_videos]];
    }
    if ([self hasProblems]) {
        [paragraphs addObject:NSLocalizedString(@"The originals on the card were not changed.", nil)];
    }
    return [paragraphs componentsJoinedByString:@"\n\n"];
}

@end
