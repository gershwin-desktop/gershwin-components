/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLLibraryFolder.h"
#import "PLPhoto.h"

@implementation PLLibraryFolder

+ (NSString *)defaultPath
{
    NSString *chosen = [[NSUserDefaults standardUserDefaults] stringForKey:@"PictureLibraryFolder"];
    if ([chosen length] > 0) {
        return [chosen stringByExpandingTildeInPath];
    }
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Pictures"]
        stringByAppendingPathComponent:@"PictureLibrary"];
}

- (instancetype)initWithPath:(NSString *)path
{
    self = [super init];
    if (self) {
        _path = [path copy];
    }
    return self;
}

- (NSString *)databasePath
{
    return [_path stringByAppendingPathComponent:@"Library.sqlite"];
}

- (NSString *)originalsPath
{
    return [_path stringByAppendingPathComponent:@"Originals"];
}

- (NSString *)thumbnailsPath
{
    return [_path stringByAppendingPathComponent:@"Thumbnails"];
}

- (NSString *)fileOfPhoto:(PLPhoto *)photo
{
    if (photo.referenced || [photo.path isAbsolutePath]) {
        return photo.path;
    }
    return [_path stringByAppendingPathComponent:photo.path];
}

- (NSString *)thumbnailFolderOf:(int64_t)photoID
{
    // A hundred folders keep any one from holding too many files
    return [[self thumbnailsPath] stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%02lld", (long long)(photoID % 100)]];
}

- (NSString *)thumbnailOfPhoto:(PLPhoto *)photo
{
    NSString *name = [NSString stringWithFormat:@"%lld-%ld.jpg", (long long)photo.photoID, (long)photo.editRevision];
    return [[self thumbnailFolderOf:photo.photoID] stringByAppendingPathComponent:name];
}

- (NSArray *)thumbnailsOfPhotoID:(int64_t)photoID
{
    NSString *folder = [self thumbnailFolderOf:photoID];
    NSString *prefix = [NSString stringWithFormat:@"%lld-", (long long)photoID];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]) {
        if ([name hasPrefix:prefix]) {
            [found addObject:[folder stringByAppendingPathComponent:name]];
        }
    }
    return found;
}

- (NSString *)relativePathForImportOf:(NSString *)name date:(NSDate *)date
{
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
    [cal setTimeZone:[NSTimeZone defaultTimeZone]];
    NSDateComponents *c = [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                 fromDate:date];
    NSString *day = [NSString stringWithFormat:@"%04ld/%02ld/%02ld", (long)[c year], (long)[c month], (long)[c day]];
    NSString *folder = [@"Originals" stringByAppendingPathComponent:day];
    NSString *base = [name stringByDeletingPathExtension];
    NSString *ext = [name pathExtension];
    NSString *candidate = name;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSUInteger n = 2;
    while ([fm fileExistsAtPath:[[_path stringByAppendingPathComponent:folder]
                                    stringByAppendingPathComponent:candidate]]) {
        candidate = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n++];
        if ([ext length] > 0) {
            candidate = [candidate stringByAppendingPathExtension:ext];
        }
    }
    return [folder stringByAppendingPathComponent:candidate];
}

+ (BOOL)isPictureFile:(NSString *)path
{
    static NSSet *extensions;
    if (extensions == nil) {
        extensions = [NSSet setWithObjects:@"jpg", @"jpeg", @"jpe", @"png", @"tif", @"tiff", @"gif", nil];
    }
    return [extensions containsObject:[[path pathExtension] lowercaseString]];
}

+ (NSArray *)pictureFilesAtPaths:(NSArray *)paths
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *files = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *path in paths) {
        BOOL folder = NO;
        if (![fm fileExistsAtPath:path isDirectory:&folder]) {
            continue;
        }
        if (!folder) {
            if ([self isPictureFile:path] && ![seen containsObject:path]) {
                [seen addObject:path];
                [files addObject:path];
            }
            continue;
        }
        NSMutableArray *inside = [NSMutableArray array];
        NSDirectoryEnumerator *e = [fm enumeratorAtPath:path];
        NSString *relative;
        while ((relative = [e nextObject]) != nil) {
            // Hidden files and folders are the system's, not photos
            if ([[relative lastPathComponent] hasPrefix:@"."]) {
                if ([[[e fileAttributes] fileType] isEqual:NSFileTypeDirectory]) {
                    [e skipDescendents];
                }
                continue;
            }
            if ([self isPictureFile:relative]) {
                [inside addObject:[path stringByAppendingPathComponent:relative]];
            }
        }
        [inside sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            return [a compare:b options:NSCaseInsensitiveSearch | NSNumericSearch];
        }];
        for (NSString *f in inside) {
            if (![seen containsObject:f]) {
                [seen addObject:f];
                [files addObject:f];
            }
        }
    }
    return files;
}

@end
