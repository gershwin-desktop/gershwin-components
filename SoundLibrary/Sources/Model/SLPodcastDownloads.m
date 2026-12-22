/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPodcastDownloads.h"
#import "SLOrganizer.h"

@implementation SLPodcastDownloads
{
    NSString *_path;
    NSMutableDictionary *_files;
}

- (instancetype)initWithFile:(NSString *)path folder:(NSString *)folder
{
    if ((self = [super init])) {
        _path = [path copy];
        _folder = [folder copy];
        NSData *data = [NSData dataWithContentsOfFile:path];
        id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0
                                                                     format:NULL error:NULL] : nil;
        if (![plist isKindOfClass:[NSDictionary class]]) {
            plist = nil;
        }
        _files = [NSMutableDictionary dictionary];
        NSDictionary *files = plist[@"Files"];
        if ([files isKindOfClass:[NSDictionary class]]) {
            [_files addEntriesFromDictionary:files];
        }
    }
    return self;
}

- (NSString *)fileOfEpisode:(NSString *)episodeID
{
    NSString *path = episodeID ? _files[episodeID] : nil;
    return path && [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

- (void)setFile:(NSString *)path ofEpisode:(NSString *)episodeID
{
    if (episodeID && path) {
        _files[episodeID] = path;
    }
}

- (void)forgetEpisode:(NSString *)episodeID
{
    if (episodeID) {
        [_files removeObjectForKey:episodeID];
    }
}

- (NSDictionary *)files
{
    return [_files copy];
}

- (long long)sizeOfEpisodes:(NSArray *)episodeIDs
{
    NSFileManager *fm = [NSFileManager defaultManager];
    long long total = 0;
    for (NSString *episodeID in episodeIDs) {
        NSString *path = _files[episodeID];
        if (path) {
            total += (long long)[[fm attributesOfItemAtPath:path error:NULL] fileSize];
        }
    }
    return total;
}

- (NSUInteger)removeEpisodes:(NSArray *)episodeIDs except:(NSString *)keepID
{
    NSUInteger removed = 0;
    for (NSString *episodeID in episodeIDs) {
        NSString *path = _files[episodeID];
        if (path == nil || [episodeID isEqual:keepID]) {
            continue;
        }
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        [self forgetEpisode:episodeID];
        removed++;
    }
    return removed;
}

- (long long)totalSize
{
    return [self sizeOfEpisodes:[_files allKeys]];
}

- (NSString *)pathForEpisodeTitled:(NSString *)title show:(NSString *)show
                               URL:(NSString *)url mimeType:(NSString *)mimeType
{
    NSString *ext = [[[[NSURL URLWithString:url ?: @""] path] pathExtension] lowercaseString];
    if ([ext length] == 0 || [ext length] > 5) {
        NSDictionary *byType = @{@"audio/mpeg": @"mp3", @"audio/mp3": @"mp3", @"audio/mp4": @"m4a",
                                 @"audio/x-m4a": @"m4a", @"audio/aac": @"aac", @"audio/ogg": @"ogg",
                                 @"audio/opus": @"opus", @"audio/flac": @"flac", @"audio/wav": @"wav",
                                 @"audio/x-wav": @"wav", @"video/mp4": @"mp4"};
        ext = byType[[mimeType lowercaseString] ?: @""] ?: @"mp3";
    }
    NSString *dir = [_folder stringByAppendingPathComponent:SLSafeFileName(show, @"Podcast")];
    NSString *name = [SLSafeFileName(title, @"Episode") stringByAppendingPathExtension:ext];
    NSSet *taken = [NSSet setWithArray:[_files allValues]];
    return SLUniquePath([dir stringByAppendingPathComponent:name], ^BOOL(NSString *p) {
        return [taken containsObject:p] || [[NSFileManager defaultManager] fileExistsAtPath:p];
    });
}

- (BOOL)save
{
    NSDictionary *plist = @{@"Files": _files};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:NULL];
    return data && [data writeToFile:_path atomically:YES];
}

@end

NSString *SLPodcastArtworkFileName(NSString *feedURL)
{
    // FNV-1a over the address: short, stable and safe as a file name
    const char *bytes = [feedURL ?: @"" UTF8String];
    unsigned long long hash = 1469598103934665603ULL;
    for (; *bytes; bytes++) {
        hash ^= (unsigned char)*bytes;
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%016llx.image", hash];
}
