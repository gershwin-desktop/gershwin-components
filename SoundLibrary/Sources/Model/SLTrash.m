/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLTrash.h"

NSString *SLTrashFolder(void)
{
    return [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
}

NSString *SLTrashNameFor(NSString *name, BOOL (^taken)(NSString *name))
{
    if (!taken(name)) {
        return name;
    }
    NSString *ext = [name pathExtension];
    NSString *base = [name stringByDeletingPathExtension];
    for (NSUInteger count = 1; ; count++) {
        NSString *candidate = count == 1
            ? [base stringByAppendingString:@"_copy"]
            : [base stringByAppendingFormat:@"_copy%lu", (unsigned long)count];
        if ([ext length] > 0) {
            candidate = [candidate stringByAppendingPathExtension:ext];
        }
        if (!taken(candidate)) {
            return candidate;
        }
    }
}

NSDictionary *SLMoveFilesToTrash(NSArray *paths, NSString *trashFolder)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *moves = [NSMutableDictionary dictionary];
    if (![fm fileExistsAtPath:trashFolder]
        && ![fm createDirectoryAtPath:trashFolder withIntermediateDirectories:YES
                           attributes:nil error:NULL]) {
        return moves;
    }
    for (NSString *path in paths) {
        if (moves[path] != nil || ![fm fileExistsAtPath:path]) {
            continue;
        }
        NSString *name = SLTrashNameFor([path lastPathComponent], ^BOOL(NSString *n) {
            return [fm fileExistsAtPath:[trashFolder stringByAppendingPathComponent:n]];
        });
        NSString *dest = [trashFolder stringByAppendingPathComponent:name];
        if ([fm moveItemAtPath:path toPath:dest error:NULL]) {
            moves[path] = dest;
        }
    }
    return moves;
}

NSArray *SLPutBackFromTrash(NSDictionary *moves)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *failed = [NSMutableArray array];
    for (NSString *original in moves) {
        // The album folder may have been tidied away meanwhile
        [fm createDirectoryAtPath:[original stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES attributes:nil error:NULL];
        if ([fm fileExistsAtPath:original]
            || ![fm moveItemAtPath:moves[original] toPath:original error:NULL]) {
            [failed addObject:original];
        }
    }
    return failed;
}
