/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLExporter.h"
#import "PLBitmapIO.h"
#import "PLRender.h"
#import "PLPhoto.h"
#import "PLLibraryFolder.h"
#import "PLMainThread.h"

@implementation PLExportOptions

- (instancetype)init
{
    self = [super init];
    if (self) {
        _quality = 0.9;
        _namesFromTitles = YES;
    }
    return self;
}

@end

@implementation PLExporter
{
    PLLibraryFolder *_folder;
}

- (instancetype)initWithFolder:(PLLibraryFolder *)folder
{
    self = [super init];
    if (self) {
        _folder = folder;
    }
    return self;
}

+ (NSString *)baseNameForTitle:(NSString *)title originalName:(NSString *)originalName fromTitles:(BOOL)fromTitles
{
    NSString *name = fromTitles && [title length] > 0 ? title : [originalName stringByDeletingPathExtension];
    if ([name length] == 0) {
        name = @"Photo";
    }
    // Slashes would make folders; a leading dot would hide the file
    name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    while ([name hasPrefix:@"."]) {
        name = [name substringFromIndex:1];
    }
    return [name length] > 0 ? name : @"Photo";
}

- (void)exportPhotos:(NSArray *)photos toDirectory:(NSString *)directory options:(PLExportOptions *)options
            progress:(void (^)(NSUInteger, NSUInteger))progress
          completion:(void (^)(NSUInteger, NSArray *))completion
{
    // What the thread needs, taken here: the photos may change meanwhile
    NSMutableArray *jobs = [NSMutableArray array];
    for (PLPhoto *p in photos) {
        [jobs addObject:@{@"path": [_folder fileOfPhoto:p], @"photo": [p copy],
                          @"name": [PLExporter baseNameForTitle:p.title originalName:p.originalName
                                                     fromTitles:options.namesFromTitles]}];
    }
    BOOL png = options.png;
    NSUInteger maxSide = options.maxSide;
    double quality = options.quality;
    void (^progressBlock)(NSUInteger, NSUInteger) = [progress copy];
    void (^completionBlock)(NSUInteger, NSArray *) = [completion copy];
    NSThread *thread = [[NSThread alloc] initWithBlock:^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableArray *failed = [NSMutableArray array];
        NSUInteger written = 0;
        NSUInteger done = 0;
        NSUInteger total = [jobs count];
        for (NSDictionary *job in jobs) {
            @autoreleasepool {
                PLPhoto *p = job[@"photo"];
                PLBitmap *bitmap = PLRenderFile(job[@"path"], p.orientation, p.edits, maxSide, p.width, p.height);
                NSData *data = bitmap ? PLEncodeBitmap(bitmap, png, quality) : nil;
                NSString *ext = png ? @"png" : @"jpg";
                NSString *base = job[@"name"];
                NSString *target = [directory stringByAppendingPathComponent:[base stringByAppendingPathExtension:ext]];
                NSUInteger n = 2;
                while ([fm fileExistsAtPath:target]) {
                    NSString *numbered = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n++];
                    target = [directory stringByAppendingPathComponent:[numbered stringByAppendingPathExtension:ext]];
                }
                if (data && [data writeToFile:target atomically:YES]) {
                    written++;
                } else {
                    [failed addObject:p.originalName ?: base];
                }
                done++;
                NSUInteger now = done;
                if (progressBlock) {
                    PLOnMainThread(^{
                        progressBlock(now, total);
                    });
                }
            }
        }
        PLOnMainThread(^{
            if (completionBlock) {
                completionBlock(written, failed);
            }
        });
    }];
    [thread start];
}

@end
