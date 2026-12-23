/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTLayerFiles.h"
#import "BTPrefix.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/fs.h>
#endif

static NSString * const removedPrefix = @".wh.";
static NSString * const replacedMark = @".wh..wh..opq";
/* Wine's drives are layers of their own, see -[BTLayeredPrefix prepareDrivesWithError:]. */
static NSString * const drivesName = @"dosdevices";

enum { blockSize = 1 << 20 };

static const char *representation(NSString *path)
{
    return [path fileSystemRepresentation];
}

static BOOL failAt(NSError **error, NSString *path)
{
    return BTPrefixFailAt(error, representation(path));
}

static BOOL isFolder(NSString *path)
{
    struct stat info;
    return lstat(representation(path), &info) == 0 && S_ISDIR(info.st_mode);
}

static BOOL exists(NSString *path)
{
    struct stat info;
    return lstat(representation(path), &info) == 0;
}

/*
 * What the same folder of several layers, the uppermost first, shows as one:
 * each name with the path that counts and, when that is a folder, the same
 * folder of the layers below that belong to it.
 */
static NSDictionary *entriesOf(NSArray *folders, NSError **error)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    /* Names that the layers further down have no say about any more. */
    NSMutableSet *settled = [NSMutableSet set];
    for (NSString *folder in folders) {
        NSArray *names = [fm contentsOfDirectoryAtPath:folder error:error];
        if (names == nil) {
            return nil;
        }
        for (NSString *name in names) {
            if ([name hasPrefix:removedPrefix] || [settled containsObject:name]) {
                continue;
            }
            NSString *path = [folder stringByAppendingPathComponent:name];
            NSMutableArray *paths = [entries objectForKey:name];
            if (!isFolder(path)) {
                [settled addObject:name];
                if (paths != nil) {
                    continue;
                }
            } else if (exists([path stringByAppendingPathComponent:replacedMark])) {
                [settled addObject:name];
            }
            if (paths == nil) {
                paths = [NSMutableArray array];
                [entries setObject:paths forKey:name];
            }
            [paths addObject:path];
        }
        /* Only now: a layer can have a name and its mark, from a file removed
           and made again. */
        for (NSString *name in names) {
            if ([name hasPrefix:removedPrefix]) {
                [settled addObject:[name substringFromIndex:[removedPrefix length]]];
            }
        }
    }
    return entries;
}

static BOOL copyBytes(int from, int to)
{
#ifdef FICLONE
    if (ioctl(to, FICLONE, from) == 0) {
        return YES;
    }
#endif
    BOOL ok = YES;
    char *block = malloc(blockSize);
    ssize_t count = 0;
    while (ok && (count = read(from, block, blockSize)) > 0) {
        ssize_t done = 0;
        while (ok && done < count) {
            ssize_t written = write(to, block + done, (size_t)(count - done));
            ok = written > 0;
            done += written;
        }
    }
    free(block);
    return ok && count == 0;
}

static BOOL copyFile(NSString *path, NSString *target, const struct stat *info, NSError **error)
{
    int from = open(representation(path), O_RDONLY | O_CLOEXEC);
    if (from < 0) {
        return failAt(error, path);
    }
    int to = open(representation(target), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (to < 0) {
        close(from);
        return failAt(error, target);
    }
    /* Installers tell the version of a file by its date; the rights last,
       since the umask has no say in them. */
    struct timespec times[2] = { info->st_atim, info->st_mtim };
    BOOL ok = (copyBytes(from, to) && futimens(to, times) == 0 && fchmod(to, info->st_mode & 07777) == 0)
        || failAt(error, target);
    close(from);
    close(to);
    return ok;
}

static BOOL copyLink(NSString *path, NSString *target, NSError **error)
{
    char leads[PATH_MAX];
    ssize_t length = readlink(representation(path), leads, sizeof(leads) - 1);
    if (length < 0) {
        return failAt(error, path);
    }
    leads[length] = '\0';
    return symlink(leads, representation(target)) == 0 || failAt(error, target);
}

static BOOL isDrives(NSString *name, BOOL isTop)
{
    return isTop && [name isEqual:drivesName];
}

static BOOL copyFolders(NSArray *folders, NSString *target, BOOL isTop, NSError **error)
{
    struct stat info;
    NSDictionary *entries = entriesOf(folders, error);
    if (entries == nil) {
        return NO;
    }
    if (stat(representation([folders objectAtIndex:0]), &info) != 0) {
        return failAt(error, [folders objectAtIndex:0]);
    }
    if (mkdir(representation(target), 0700) != 0) {
        return failAt(error, target);
    }
    for (NSString *name in entries) {
        NSArray *paths = [entries objectForKey:name];
        NSString *path = [paths objectAtIndex:0];
        NSString *copy = [target stringByAppendingPathComponent:name];
        struct stat entry;
        if (isDrives(name, isTop)) {
            continue;
        }
        if (lstat(representation(path), &entry) != 0) {
            return failAt(error, path);
        }
        if (S_ISDIR(entry.st_mode)) {
            if (!copyFolders(paths, copy, NO, error)) {
                return NO;
            }
        } else if (S_ISLNK(entry.st_mode)) {
            if (!copyLink(path, copy, error)) {
                return NO;
            }
        } else if (S_ISREG(entry.st_mode)) {
            if (!copyFile(path, copy, &entry, error)) {
                return NO;
            }
        } else {
            errno = EINVAL;
            return failAt(error, path);
        }
    }
    return chmod(representation(target), info.st_mode & 07777) == 0 || failAt(error, target);
}

@implementation BTLayerFiles

+ (BOOL)copyLayers:(NSArray *)layers toFolder:(NSString *)folder error:(NSError **)error
{
    return copyFolders(layers, folder, YES, error);
}

/* -1 when they could not be read. */
static int haveSameBytes(NSString *one, NSString *other)
{
    int result = -1;
    int first = open(representation(one), O_RDONLY | O_CLOEXEC);
    int second = open(representation(other), O_RDONLY | O_CLOEXEC);
    char *block = malloc(2 * blockSize);
    while (first >= 0 && second >= 0 && result < 0) {
        ssize_t count = read(first, block, blockSize);
        ssize_t same = 0;
        while (count > 0 && same < count) {
            ssize_t more = read(second, block + blockSize + same, (size_t)(count - same));
            if (more <= 0) {
                break;
            }
            same += more;
        }
        if (count < 0 || same != count) {
            break;
        }
        if (count == 0) {
            result = 1;
        } else if (memcmp(block, block + blockSize, (size_t)count) != 0) {
            result = 0;
        }
    }
    int reason = errno;
    free(block);
    if (first >= 0) {
        close(first);
    }
    if (second >= 0) {
        close(second);
    }
    errno = reason;
    return result;
}

/* Whether a layer without it would show the same as path; -1 when that cannot be told. */
static int isSame(NSString *path, const struct stat *info, NSString *below, NSError **error)
{
    struct stat other;
    if (lstat(representation(below), &other) != 0) {
        failAt(error, below);
        return -1;
    }
    if (info->st_mode != other.st_mode) {
        return 0;
    }
    if (S_ISLNK(info->st_mode)) {
        NSFileManager *fm = [NSFileManager defaultManager];
        return [[fm pathContentOfSymbolicLinkAtPath:path] isEqual:[fm pathContentOfSymbolicLinkAtPath:below]];
    }
    if (info->st_size != other.st_size) {
        return 0;
    }
    int same = haveSameBytes(path, below);
    if (same < 0) {
        failAt(error, path);
    }
    return same;
}

/* A folder of the new layer is made when the first entry goes into it. */
static BOOL moveInto(NSString *path, NSString *layerFolder, NSError **error)
{
    NSString *target = [layerFolder stringByAppendingPathComponent:[path lastPathComponent]];
    return [[NSFileManager defaultManager] createDirectoryAtPath:layerFolder withIntermediateDirectories:YES
                                                      attributes:nil error:error]
        && (rename(representation(path), representation(target)) == 0 || failAt(error, target));
}

static BOOL markRemoved(NSString *name, NSString *layerFolder, NSError **error)
{
    NSString *mark = [layerFolder stringByAppendingPathComponent:[removedPrefix stringByAppendingString:name]];
    if (![[NSFileManager defaultManager] createDirectoryAtPath:layerFolder withIntermediateDirectories:YES
                                                    attributes:nil error:error]) {
        return NO;
    }
    int file = open(representation(mark), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644);
    if (file < 0) {
        return failAt(error, mark);
    }
    close(file);
    return YES;
}

static BOOL moveChanges(NSString *folder, NSArray *below, NSString *layerFolder, BOOL isTop, NSError **error)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *entries = entriesOf(below, error);
    NSArray *names = [fm contentsOfDirectoryAtPath:folder error:error];
    if (entries == nil || names == nil) {
        return NO;
    }
    for (NSString *name in names) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        NSArray *paths = [entries objectForKey:name];
        struct stat info;
        if (isDrives(name, isTop)) {
            continue;
        }
        if ([name hasPrefix:removedPrefix]) {
            /* It would remove another file from the layers. */
            errno = EINVAL;
            return failAt(error, path);
        }
        if (lstat(representation(path), &info) != 0) {
            return failAt(error, path);
        }
        if (paths != nil && S_ISDIR(info.st_mode) && isFolder([paths objectAtIndex:0])) {
            if (!moveChanges(path, paths, [layerFolder stringByAppendingPathComponent:name], NO, error)) {
                return NO;
            }
            continue;
        }
        if (paths != nil && !S_ISDIR(info.st_mode) && !isTop) {
            int same = isSame(path, &info, [paths objectAtIndex:0], error);
            if (same < 0) {
                return NO;
            }
            if (same) {
                continue;
            }
        }
        if (!moveInto(path, layerFolder, error)) {
            return NO;
        }
    }
    NSSet *present = [NSSet setWithArray:names];
    for (NSString *name in entries) {
        if (![present containsObject:name] && !isDrives(name, isTop) && !markRemoved(name, layerFolder, error)) {
            return NO;
        }
    }
    return YES;
}

+ (BOOL)moveChangesOfFolder:(NSString *)folder
                 fromLayers:(NSArray *)layers
                    toLayer:(NSString *)layer
                      error:(NSError **)error
{
    /* Even one without changes is a layer. */
    return (mkdir(representation(layer), 0755) == 0 || failAt(error, layer))
        && moveChanges(folder, layers, layer, YES, error);
}

@end
