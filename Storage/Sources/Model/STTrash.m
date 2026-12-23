/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STTrash.h"
#import "STFormat.h"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *STTrashFolder(void)
{
    return [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
}

NSString *STTrashNameFor(NSString *name, BOOL (^taken)(NSString *name))
{
    if (!taken(name)) {
        return name;
    }
    NSString *ext = [name pathExtension];
    NSString *base = [name stringByDeletingPathExtension];
    NSUInteger count;
    for (count = 1;; count++) {
        NSString *candidate = count == 1 ? [base stringByAppendingString:@"_copy"]
                                         : [base stringByAppendingFormat:@"_copy%lu", (unsigned long)count];
        if ([ext length] > 0) {
            candidate = [candidate stringByAppendingPathExtension:ext];
        }
        if (!taken(candidate)) {
            return candidate;
        }
    }
}

/* The raw bytes of a name made from "_copy" variants, kept as bytes so a
 * name that is not UTF-8 reaches the trash unchanged. */
static NSData *trashNameBytes(NSData *name, NSString *trashFolder)
{
    const char *folder = [trashFolder fileSystemRepresentation];
    NSString *shown = STNameFromBytes([name bytes], [name length]);
    BOOL (^taken)(NSString *) = ^BOOL(NSString *candidate) {
        NSData *bytes = [candidate isEqual:shown] ? name : [candidate dataUsingEncoding:NSUTF8StringEncoding];
        NSMutableData *full = [NSMutableData dataWithBytes:folder length:strlen(folder)];
        [full appendBytes:"/" length:1];
        [full appendData:bytes];
        [full appendBytes:"" length:1];
        struct stat st;
        return lstat([full bytes], &st) == 0;
    };
    NSString *chosen = STTrashNameFor(shown, taken);
    if ([chosen isEqual:shown]) {
        return name;
    }
    return [chosen dataUsingEncoding:NSUTF8StringEncoding];
}

BOOL STPathExists(NSData *pathBytes)
{
    char path[PATH_MAX];
    if ([pathBytes length] == 0 || [pathBytes length] >= sizeof path) {
        return NO;
    }
    memcpy(path, [pathBytes bytes], [pathBytes length]);
    path[[pathBytes length]] = 0;
    struct stat st;
    return lstat(path, &st) == 0 || errno != ENOENT;
}

BOOL STIsInTrash(NSData *pathBytes, NSString *trashFolder)
{
    struct stat trash;
    if (trashFolder == nil || stat([trashFolder fileSystemRepresentation], &trash) != 0) {
        return NO;
    }
    /* Compared by disk and inode, folder by folder upwards, so another
     * spelling of the same place (a link, "..") is recognized too. */
    char path[PATH_MAX];
    if ([pathBytes length] == 0 || [pathBytes length] >= sizeof path) {
        return NO;
    }
    memcpy(path, [pathBytes bytes], [pathBytes length]);
    path[[pathBytes length]] = 0;
    struct stat st;
    if (lstat(path, &st) != 0) {
        return NO;
    }
    for (;;) {
        if (st.st_dev == trash.st_dev && st.st_ino == trash.st_ino) {
            return YES;
        }
        char *slash = strrchr(path, '/');
        if (slash == NULL || slash == path) {
            break;
        }
        *slash = 0;
        if (stat(path, &st) != 0) {
            break;
        }
    }
    return NO;
}

BOOL STMoveToTrash(NSData *pathBytes, NSString *trashFolder, NSString **reason)
{
    NSMutableData *source = [pathBytes mutableCopy];
    [source appendBytes:"" length:1];
    const char *src = [source bytes];
    struct stat st;
    if (lstat(src, &st) != 0) {
        if (reason) {
            *reason = NSLocalizedString(@"It is no longer there.", @"trash failure");
        }
        return NO;
    }
    if (STIsInTrash(pathBytes, trashFolder)) {
        if (reason) {
            *reason = NSLocalizedString(@"It is already in the Trash.", @"trash failure");
        }
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:trashFolder]
        && ![fm createDirectoryAtPath:trashFolder withIntermediateDirectories:YES attributes:nil error:NULL]) {
        if (reason) {
            *reason = NSLocalizedString(@"The Trash folder could not be made.", @"trash failure");
        }
        return NO;
    }
    const char *slash = strrchr(src, '/');
    const char *base = slash ? slash + 1 : src;
    NSData *name = [NSData dataWithBytes:base length:strlen(base)];
    NSData *target = trashNameBytes(name, trashFolder);
    const char *folder = [trashFolder fileSystemRepresentation];
    NSMutableData *dest = [NSMutableData dataWithBytes:folder length:strlen(folder)];
    [dest appendBytes:"/" length:1];
    [dest appendData:target];
    [dest appendBytes:"" length:1];

    if (rename(src, [dest bytes]) == 0) {
        return YES;
    }
    int failure = errno;
    if (failure == EXDEV) {
        /* On another disk: the file manager copies it over and removes the
         * original, and so do we.  Only for names it can spell. */
        NSString *from = STPathFromBytes([pathBytes bytes], [pathBytes length]);
        NSString *to = STPathFromBytes([dest bytes], [dest length] - 1);
        NSError *error = nil;
        if (from != nil && to != nil && [fm moveItemAtPath:from toPath:to error:&error]) {
            return YES;
        }
        if (reason) {
            *reason = [error localizedDescription]
                ?: NSLocalizedString(@"It is on another disk and could not be copied to the Trash.", @"trash failure");
        }
        return NO;
    }
    if (reason) {
        if (failure == EACCES || failure == EPERM || failure == EROFS) {
            *reason = NSLocalizedString(@"You do not have permission to move it.", @"trash failure");
        } else {
            *reason = [NSString stringWithUTF8String:strerror(failure)];
        }
    }
    return NO;
}
