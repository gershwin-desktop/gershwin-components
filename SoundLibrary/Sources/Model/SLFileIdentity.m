/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLFileIdentity.h"
#import "SLTrack.h"
#include <sys/stat.h>
#include <dirent.h>

// Durations read by different decoders differ by a few frames
static const NSInteger kDurationTolerance = 1000;

static NSTimeInterval modificationTime(const struct stat *st)
{
    // st_mtim (POSIX 2008) on Linux and the BSDs alike
    double seconds = (double)st->st_mtim.tv_sec + (double)st->st_mtim.tv_nsec / 1e9;
    return seconds - NSTimeIntervalSince1970;
}

static SLFileRecord *recordOfStat(NSString *path, const struct stat *st)
{
    SLFileRecord *r = [[SLFileRecord alloc] init];
    r.path = path;
    r.device = (unsigned long long)st->st_dev;
    r.inode = (unsigned long long)st->st_ino;
    r.size = (long long)st->st_size;
    r.modified = modificationTime(st);
    return r;
}

@implementation SLFileRecord

+ (instancetype)recordOfFileAtPath:(NSString *)path
{
    struct stat st;
    if ([path length] == 0 || stat([path fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode)) {
        return nil;
    }
    return recordOfStat(path, &st);
}

+ (instancetype)recordOfTrack:(SLTrack *)track
{
    SLFileRecord *r = [[SLFileRecord alloc] init];
    r.path = [track path];
    r.device = track.fileDevice;
    r.inode = track.fileInode;
    // Before its file was first seen, the size the tags were read with
    r.size = track.fileSize > 0 ? track.fileSize : track.size;
    r.modified = track.fileModified;
    r.tagsRead = YES;
    r.duration = track.totalTime;
    r.name = track.name;
    r.artist = track.artist;
    r.album = track.album;
    return r;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<SLFileRecord %@ %llu:%llu %lld>", _path, _device, _inode, _size];
}

@end

BOOL SLTrackTakeFileIdentity(SLTrack *track, SLFileRecord *file)
{
    if (file == nil) {
        return NO;
    }
    NSUInteger before = track.revision;
    track.fileDevice = file.device;
    track.fileInode = file.inode;
    track.fileSize = file.size;
    track.fileModified = file.modified;
    return track.revision != before;
}

static BOOL sameText(NSString *a, NSString *b)
{
    return [a ?: @"" isEqualToString:b ?: @""];
}

SLFileRecord *SLMatchMovedFile(SLFileRecord *wanted, NSArray *candidates,
                               void (^readTags)(SLFileRecord *candidate))
{
    if (wanted.inode != 0) {
        NSMutableArray *same = [NSMutableArray array];
        for (SLFileRecord *c in candidates) {
            // An inode freed by a deleted file can be another file's now:
            // a moved file keeps its size or at least its time
            if (c.device == wanted.device && c.inode == wanted.inode
                && (c.size == wanted.size || c.modified == wanted.modified)) {
                [same addObject:c];
            }
        }
        if ([same count] == 1) {
            return same[0];
        }
        if ([same count] > 1) {
            // Hard links: each is the file, none is the place
            return nil;
        }
    }
    // Without a duration or a name, a size alone says too little
    if (wanted.size <= 0 || (wanted.duration <= 0 && [wanted.name length] == 0)) {
        return nil;
    }
    SLFileRecord *found = nil;
    for (SLFileRecord *c in candidates) {
        if (c.size != wanted.size) {
            continue;
        }
        if (!c.tagsRead && readTags) {
            readTags(c);
        }
        if (!c.tagsRead || labs((long)(c.duration - wanted.duration)) > kDurationTolerance
            || !sameText(c.name, wanted.name) || !sameText(c.artist, wanted.artist)
            || !sameText(c.album, wanted.album)) {
            continue;
        }
        if (found) {
            // Two copies: which one the song is, only the listener knows
            return nil;
        }
        found = c;
    }
    return found;
}

NSArray *SLFoldersToSearchForMissingFile(NSString *path, BOOL (^exists)(NSString *folder))
{
    NSString *folder = [path stringByDeletingLastPathComponent];
    while ([folder length] > 1 && !exists(folder)) {
        folder = [folder stringByDeletingLastPathComponent];
    }
    if ([folder length] <= 1) {
        // Nothing of the old place is left but the root: no search there
        return @[];
    }
    NSString *above = [folder stringByDeletingLastPathComponent];
    if ([above length] <= 1) {
        return @[folder];
    }
    return @[folder, above];
}

static void scanFolder(NSString *folder, NSUInteger depth, NSUInteger maxDepth, NSSet *excluded,
                       NSMutableSet *visited, NSMutableArray *found, NSUInteger *budget)
{
    if (*budget == 0 || [visited containsObject:folder]) {
        return;
    }
    [visited addObject:folder];
    DIR *dir = opendir([folder fileSystemRepresentation]);
    if (dir == NULL) {
        return;
    }
    NSMutableArray *subfolders = [NSMutableArray array];
    struct dirent *entry;
    while (*budget > 0 && (entry = readdir(dir)) != NULL) {
        if (entry->d_name[0] == '.') {
            continue;
        }
        (*budget)--;
        NSString *name = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:entry->d_name
                                                                                    length:strlen(entry->d_name)];
        NSString *path = [folder stringByAppendingPathComponent:name];
        struct stat st;
        // lstat: a link to a folder above would make the search go round
        if (lstat([path fileSystemRepresentation], &st) != 0) {
            continue;
        }
        if (S_ISDIR(st.st_mode)) {
            [subfolders addObject:path];
        } else if (S_ISREG(st.st_mode) && ![excluded containsObject:path]) {
            [found addObject:recordOfStat(path, &st)];
        }
    }
    closedir(dir);
    if (depth >= maxDepth) {
        return;
    }
    for (NSString *sub in subfolders) {
        scanFolder(sub, depth + 1, maxDepth, excluded, visited, found, budget);
    }
}

NSArray *SLScanFolders(NSArray *folders, NSSet *excluded, NSUInteger limit, NSUInteger maxDepth)
{
    NSMutableArray *found = [NSMutableArray array];
    NSMutableSet *visited = [NSMutableSet set];
    NSUInteger budget = limit;
    for (NSString *folder in folders) {
        scanFolder([folder stringByStandardizingPath], 0, maxDepth, excluded, visited, found, &budget);
    }
    return found;
}
