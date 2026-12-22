/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWineLinks.h"

#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <limits.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

NSString * const BTWineLinksErrorDomain = @"io.github.gershwin-desktop.Bottler.WineLinks";

/* Where Wine keeps the files it copies into a Windows folder. */
static NSArray *sourceFolders(void)
{
    return @[@"lib/wine/x86_64-windows", @"lib/wine/i386-windows", @"share/wine/mono",
             @"share/wine/nls", @"share/wine/fonts", @"share/wine/winmd"];
}

static BOOL fail(NSError **error, NSString *path, int code)
{
    if (error != NULL) {
        NSString *text = [NSString stringWithFormat:
            NSLocalizedString(@"The file \"%@\" could not be changed: %s.", @"Error with a file and the reason"),
            path, strerror(code)];
        *error = [NSError errorWithDomain:BTWineLinksErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

static NSString *pathString(const char *path)
{
    return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
}

/* Calls the block for every file and link below the folder, never following
   a link; stops when it returns NO. */
static BOOL eachFile(NSString *folder, NSError **error, BOOL (^block)(FTSENT *entry))
{
    char *roots[] = { (char *)[folder fileSystemRepresentation], NULL };
    FTS *walk = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (walk == NULL) {
        return fail(error, folder, errno);
    }
    BOOL ok = YES;
    FTSENT *entry;
    errno = 0;
    while (ok && (entry = fts_read(walk)) != NULL) {
        if (entry->fts_info == FTS_ERR || entry->fts_info == FTS_DNR || entry->fts_info == FTS_NS) {
            ok = fail(error, pathString(entry->fts_path), entry->fts_errno);
        } else if (entry->fts_info == FTS_F || entry->fts_info == FTS_SL || entry->fts_info == FTS_SLNONE) {
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            ok = block(entry);
            if (!ok && error != NULL) {
                [*error retain];
            }
            [pool release];
            if (!ok && error != NULL) {
                [*error autorelease];
            }
        }
        errno = 0;
    }
    if (ok && errno != 0) {
        ok = fail(error, folder, errno);
    }
    fts_close(walk);
    return ok;
}

static NSString *sizeAndName(const char *name, off_t size)
{
    return [NSString stringWithFormat:@"%lld %@", (long long)size, [pathString(name) lowercaseString]];
}

static BOOL sameContents(const char *one, const char *other, off_t size)
{
    BOOL same = NO;
    int first = open(one, O_RDONLY | O_CLOEXEC);
    int second = open(other, O_RDONLY | O_CLOEXEC);
    if (first >= 0 && second >= 0) {
        if (size == 0) {
            same = YES;
        } else {
            void *a = mmap(NULL, (size_t)size, PROT_READ, MAP_PRIVATE, first, 0);
            void *b = mmap(NULL, (size_t)size, PROT_READ, MAP_PRIVATE, second, 0);
            same = a != MAP_FAILED && b != MAP_FAILED && memcmp(a, b, (size_t)size) == 0;
            if (a != MAP_FAILED) {
                munmap(a, (size_t)size);
            }
            if (b != MAP_FAILED) {
                munmap(b, (size_t)size);
            }
        }
    }
    if (first >= 0) {
        close(first);
    }
    if (second >= 0) {
        close(second);
    }
    return same;
}

/* The new file is made beside the old one and renamed over it, so that no
   moment exists in which Wine would find nothing. */
static NSString *besidePath(const char *path)
{
    return [pathString(path) stringByAppendingString:@".bottler-new"];
}

static BOOL putLink(const char *path, NSString *target, NSError **error)
{
    NSString *beside = besidePath(path);
    if (symlink([target fileSystemRepresentation], [beside fileSystemRepresentation]) != 0
        || rename([beside fileSystemRepresentation], path) != 0) {
        int code = errno;
        unlink([beside fileSystemRepresentation]);
        return fail(error, pathString(path), code);
    }
    return YES;
}

/* The place inside a Wine folder that a link names, or nil when it leads
   somewhere else, as the links to the person's own folders do. */
static NSString *placeInWine(NSString *target)
{
    for (NSString *folder in sourceFolders()) {
        NSRange range = [target rangeOfString:[NSString stringWithFormat:@"/%@/", folder]
                                      options:NSBackwardsSearch];
        if (range.location != NSNotFound) {
            return [target substringFromIndex:range.location + 1];
        }
    }
    return nil;
}

static NSString *linkTarget(const char *path)
{
    char target[PATH_MAX];
    ssize_t length = readlink(path, target, sizeof(target) - 1);
    if (length < 0) {
        return nil;
    }
    target[length] = 0;
    return pathString(target);
}

static NSString *driveOfPrefix(NSString *prefix)
{
    return [prefix stringByAppendingPathComponent:@"drive_c"];
}

@implementation BTWineLinks

+ (BOOL)linkPrefix:(NSString *)prefix toWine:(NSString *)wine error:(NSError **)error
{
    NSMutableDictionary *originals = [NSMutableDictionary dictionary];
    for (NSString *folder in sourceFolders()) {
        NSString *path = [wine stringByAppendingPathComponent:folder];
        BOOL ok = eachFile(path, error, ^BOOL(FTSENT *entry) {
            if (entry->fts_info == FTS_F) {
                NSString *key = sizeAndName(entry->fts_name, entry->fts_statp->st_size);
                NSMutableArray *paths = [originals objectForKey:key];
                if (paths == nil) {
                    paths = [NSMutableArray array];
                    [originals setObject:paths forKey:key];
                }
                [paths addObject:pathString(entry->fts_path)];
            }
            return YES;
        });
        if (!ok) {
            return NO;
        }
    }
    return eachFile(driveOfPrefix(prefix), error, ^BOOL(FTSENT *entry) {
        if (entry->fts_info != FTS_F) {
            return YES;
        }
        off_t size = entry->fts_statp->st_size;
        for (NSString *original in [originals objectForKey:sizeAndName(entry->fts_name, size)]) {
            if (sameContents(entry->fts_path, [original fileSystemRepresentation], size)) {
                return putLink(entry->fts_path, original, error);
            }
        }
        return YES;
    });
}

+ (BOOL)copyLinkedFilesInPrefix:(NSString *)prefix error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    return eachFile(driveOfPrefix(prefix), error, ^BOOL(FTSENT *entry) {
        NSString *target = entry->fts_info == FTS_F ? nil : linkTarget(entry->fts_path);
        if (target == nil || placeInWine(target) == nil) {
            return YES;
        }
        NSString *beside = besidePath(entry->fts_path);
        const char *besideName = [beside fileSystemRepresentation];
        NSError *problem = nil;
        if (![fm copyItemAtPath:target toPath:beside error:&problem]) {
            unlink(besideName);
            if (error != NULL) {
                *error = problem;
            }
            return NO;
        }
        if (chmod(besideName, 0644) != 0 || rename(besideName, entry->fts_path) != 0) {
            int code = errno;
            unlink(besideName);
            return fail(error, pathString(entry->fts_path), code);
        }
        return YES;
    });
}

+ (BOOL)pointPrefix:(NSString *)prefix atWine:(NSString *)wine error:(NSError **)error
{
    /* No program replaces this one, so it stands for all links. */
    NSString *sample = [driveOfPrefix(prefix) stringByAppendingPathComponent:@"windows/system32/ntdll.dll"];
    NSString *sampleTarget = linkTarget([sample fileSystemRepresentation]);
    if (sampleTarget == nil
        || [sampleTarget isEqual:[wine stringByAppendingPathComponent:placeInWine(sampleTarget)]]) {
        return YES;
    }
    return eachFile(driveOfPrefix(prefix), error, ^BOOL(FTSENT *entry) {
        NSString *target = entry->fts_info == FTS_F ? nil : linkTarget(entry->fts_path);
        NSString *place = target == nil ? nil : placeInWine(target);
        if (place == nil) {
            return YES;
        }
        return putLink(entry->fts_path, [wine stringByAppendingPathComponent:place], error);
    });
}

@end
