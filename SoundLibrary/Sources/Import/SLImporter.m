/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLImporter.h"
#import "PlayerAsync.h"
#import "SLLibrary.h"
#import "SLPlaylist.h"
#import "SLTrack.h"
#import "SLFileIdentity.h"
#import "SLTagMapping.h"
#import "SLOrganizer.h"
#import "SLPlaylistFiles.h"
#import "PlayerMediaInfo.h"
#include <math.h>

static const NSUInteger kBatchSize = 25;

@implementation SLImporter
{
    SLLibrary *_library;
    NSOperationQueue *_queue;
    NSUInteger _jobs;
    NSMutableArray *_failures;
}

- (instancetype)initWithLibrary:(SLLibrary *)library
{
    self = [super init];
    if (self) {
        _library = library;
        _queue = [[NSOperationQueue alloc] init];
        // One at a time: FFmpeg reads files faster one after the other on a
        // disk, and the batches arrive in the order of the folders
        [_queue setMaxConcurrentOperationCount:1];
        _failures = [NSMutableArray array];
    }
    return self;
}

- (BOOL)isBusy
{
    return _jobs > 0;
}

+ (NSString *)destinationForTrack:(SLTrack *)track inFolder:(NSString *)folder
                        extension:(NSString *)extension
{
    return SLOrganizedPath(track, folder, extension);
}

+ (NSData *)folderArtworkForFile:(NSString *)path
{
    // The names rippers and download shops leave next to an album
    static NSArray *names;
    if (names == nil) {
        names = @[@"cover", @"folder", @"front", @"album", @"albumart", @"albumartsmall"];
    }
    NSString *dir = [path stringByDeletingLastPathComponent];
    NSArray *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    for (NSString *wanted in names) {
        for (NSString *entry in entries) {
            NSString *ext = [[entry pathExtension] lowercaseString];
            if (![@[@"jpg", @"jpeg", @"png"] containsObject:ext]) {
                continue;
            }
            if ([[[entry stringByDeletingPathExtension] lowercaseString] isEqual:wanted]) {
                NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:entry]];
                if ([data length] > 0) {
                    return data;
                }
            }
        }
    }
    return nil;
}

+ (SLTrack *)trackForFile:(NSString *)path artwork:(NSData **)artwork
{
    PlayerMediaInfo *info = [PlayerMediaInfo detailedInfoForItem:path];
    if (info == nil) {
        return nil;
    }
    SLTrack *track = [[SLTrack alloc] init];
    [track setPath:path];
    track.kind = SLKindForPath(path);
    SLTrackApplyTags(track, [info tags]);
    track.totalTime = (NSInteger)llround([info duration] * 1000.0);
    track.bitRate = [info bitRate] / 1000;
    track.sampleRate = [info sampleRate];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    track.size = (long long)[attrs fileSize];
    // Which file it is, to find it again if it moves
    SLTrackTakeFileIdentity(track, [SLFileRecord recordOfFileAtPath:path]);
    NSDate *modified = [attrs fileModificationDate];
    if (modified) {
        track.dateModified = [NSDate dateWithTimeIntervalSinceReferenceDate:
                              floor([modified timeIntervalSinceReferenceDate])];
    }
    if ([track.name length] == 0) {
        track.name = [[path lastPathComponent] stringByDeletingPathExtension];
    }
    NSData *picture = [info artwork] ?: [self folderArtworkForFile:path];
    track.hasArtwork = [picture length] > 0;
    if (artwork) {
        *artwork = picture;
    }
    return track;
}

- (void)addPaths:(NSArray *)paths toPlaylist:(SLPlaylist *)playlist
{
    // A playlist file becomes a playlist of that name, with its songs
    // added to the library as they are listed
    NSMutableArray *plain = [NSMutableArray array];
    for (NSString *path in paths) {
        SLPlaylistFileType type = SLPlaylistFileTypeForPath(path);
        if (type == SLPlaylistFileUnknown) {
            [plain addObject:path];
            continue;
        }
        NSArray *entries = SLPlaylistFileEntries(SLReadPlaylistFile(path) ?: @"", type,
                                                 [path stringByDeletingLastPathComponent]);
        NSMutableArray *files = [NSMutableArray array];
        for (NSString *entry in entries) {
            // Web addresses are stations, which the Radio source keeps
            if ([entry hasPrefix:@"/"] && SLPlaylistFileTypeForPath(entry) == SLPlaylistFileUnknown) {
                [files addObject:entry];
            }
        }
        NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
        SLPlaylist *list = [_library addPlaylistNamed:[_library uniquePlaylistName:name] smartRules:nil];
        [self addPaths:files toPlaylist:list];
    }
    paths = plain;
    if ([paths count] == 0) {
        return;
    }
    NSMutableSet *known = [NSMutableSet set];
    for (SLTrack *t in [_library tracks]) {
        NSString *p = [t path];
        if (p) {
            [known addObject:p];
        }
    }
    NSString *copyInto = [_managedFolder copy];
    _jobs++;
    __weak SLImporter *weakSelf = self;
    [_queue addOperationWithBlock:^{
        [weakSelf runJob:paths known:known copyInto:copyInto playlist:playlist];
    }];
}

// Background: which files a job takes, in folder order
- (NSArray *)filesIn:(NSArray *)paths
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSSet *extensions = SLAudioFileExtensions();
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *path in paths) {
        BOOL dir = NO;
        if (![fm fileExistsAtPath:path isDirectory:&dir]) {
            continue;
        }
        if (!dir) {
            [files addObject:[path stringByStandardizingPath]];
            continue;
        }
        NSMutableArray *found = [NSMutableArray array];
        NSDirectoryEnumerator *e = [fm enumeratorAtPath:path];
        NSString *relative;
        while ((relative = [e nextObject]) != nil) {
            if ([[relative lastPathComponent] hasPrefix:@"."]) {
                if ([[[e fileAttributes] fileType] isEqual:NSFileTypeDirectory]) {
                    [e skipDescendents];
                }
                continue;
            }
            if ([extensions containsObject:[[relative pathExtension] lowercaseString]]) {
                [found addObject:[[path stringByAppendingPathComponent:relative] stringByStandardizingPath]];
            }
        }
        [found sortUsingSelector:@selector(compare:)];
        [files addObjectsFromArray:found];
    }
    return files;
}

- (void)runJob:(NSArray *)paths known:(NSMutableSet *)known copyInto:(NSString *)copyInto
      playlist:(SLPlaylist *)playlist
{
    NSArray *files;
    @autoreleasepool {
        files = [self filesIn:paths];
    }
    NSUInteger total = [files count];
    NSUInteger done = 0;
    NSMutableArray *batch = [NSMutableArray array];
    NSMutableDictionary *artwork = [NSMutableDictionary dictionary];
    NSMutableArray *failures = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *file in files) {
        @autoreleasepool {
            done++;
            if ([known containsObject:file]) {
                // Already in the library: for a playlist drop it is still wanted
                if (playlist) {
                    [batch addObject:file];
                }
            } else {
                NSData *picture = nil;
                SLTrack *track = [SLImporter trackForFile:file artwork:&picture];
                if (track == nil) {
                    [failures addObject:file];
                } else {
                    if (copyInto && ![file hasPrefix:[copyInto stringByAppendingString:@"/"]]) {
                        // Another song of the same name keeps its file
                        NSString *dest = SLUniquePath([SLImporter destinationForTrack:track inFolder:copyInto
                                                                            extension:[file pathExtension]],
                                                      ^BOOL(NSString *p) { return [fm fileExistsAtPath:p]; });
                        [fm createDirectoryAtPath:[dest stringByDeletingLastPathComponent]
                      withIntermediateDirectories:YES attributes:nil error:NULL];
                        if ([fm copyItemAtPath:file toPath:dest error:NULL]) {
                            [track setPath:dest];
                        }
                    }
                    [known addObject:file];
                    track.persistentID = [SLTrack makePersistentID];
                    if (picture) {
                        artwork[track.persistentID] = picture;
                    }
                    [batch addObject:track];
                }
            }
            if ([batch count] >= kBatchSize || done == total) {
                NSArray *items = [batch copy];
                NSDictionary *pictures = [artwork copy];
                [batch removeAllObjects];
                [artwork removeAllObjects];
                NSUInteger doneNow = done;
                PlayerRunOnMainThread(^{
                    [self deliver:items artwork:pictures playlist:playlist done:doneNow of:total];
                });
            }
        }
    }
    PlayerRunOnMainThread(^{
        [self finishJobWithFailures:failures];
    });
}

// Main thread
- (void)deliver:(NSArray *)items artwork:(NSDictionary *)artwork playlist:(SLPlaylist *)playlist
           done:(NSUInteger)done of:(NSUInteger)total
{
    NSMutableArray *added = [NSMutableArray array];
    NSMutableArray *forPlaylist = [NSMutableArray array];
    [_library beginChanges];
    for (id item in items) {
        if ([item isKindOfClass:[NSString class]]) {
            SLTrack *existing = [_library trackWithLocation:[[NSURL fileURLWithPath:item] absoluteString]];
            if (existing) {
                [forPlaylist addObject:existing];
            }
            continue;
        }
        SLTrack *track = [_library addTrack:item];
        if (track == item) {
            [added addObject:track];
        }
        [forPlaylist addObject:track];
    }
    if (playlist && [[_library playlists] containsObject:playlist]) {
        [_library addTracks:forPlaylist toPlaylist:playlist atIndex:NSNotFound];
    }
    if ([_delegate respondsToSelector:@selector(importer:didAddTracks:artwork:)]) {
        [_delegate importer:self didAddTracks:added artwork:artwork];
    }
    [_library endChanges];
    if ([_delegate respondsToSelector:@selector(importer:didProgress:of:)]) {
        [_delegate importer:self didProgress:done of:total];
    }
}

- (void)finishJobWithFailures:(NSArray *)failures
{
    [_failures addObjectsFromArray:failures];
    if (_jobs > 0) {
        _jobs--;
    }
    if (_jobs == 0) {
        NSArray *all = [_failures copy];
        [_failures removeAllObjects];
        if ([_delegate respondsToSelector:@selector(importerDidFinish:failures:)]) {
            [_delegate importerDidFinish:self failures:all];
        }
    }
}

@end
