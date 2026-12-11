/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLOrganizer.h"
#import "SLTrack.h"
#import "SLLibrary.h"

@implementation SLFileMove
@end

NSString *SLSafeFileName(NSString *name, NSString *fallback)
{
    NSString *s = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s length] == 0) {
        s = fallback;
    }
    s = [s stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    // A leading dot would hide the file or folder
    if ([s hasPrefix:@"."]) {
        s = [@"_" stringByAppendingString:[s substringFromIndex:1]];
    }
    // Most file systems allow 255 bytes a name; this leaves room for
    // the track number and the extension even in multi-byte scripts
    if ([s length] > 80) {
        s = [s substringToIndex:[s rangeOfComposedCharacterSequenceAtIndex:79].location];
    }
    return s;
}

NSString *SLOrganizedPath(SLTrack *track, NSString *folder, NSString *extension)
{
    NSString *artist = track.compilation ? @"Compilations"
        : SLSafeFileName([track displayAlbumArtist], @"Unknown Artist");
    NSString *album = SLSafeFileName(track.album, @"Unknown Album");
    NSString *name = SLSafeFileName([track displayName], @"Untitled");
    NSString *file = track.trackNumber > 0
        ? [NSString stringWithFormat:@"%02ld %@", (long)track.trackNumber, name] : name;
    if (track.discCount > 1 && track.discNumber > 0) {
        file = [NSString stringWithFormat:@"%ld-%@", (long)track.discNumber, file];
    }
    if ([extension length] > 0) {
        file = [file stringByAppendingPathExtension:[extension lowercaseString]];
    }
    return [[[folder stringByAppendingPathComponent:artist] stringByAppendingPathComponent:album]
            stringByAppendingPathComponent:file];
}

BOOL SLPathIsInFolder(NSString *path, NSString *folder)
{
    NSString *prefix = [folder hasSuffix:@"/"] ? folder : [folder stringByAppendingString:@"/"];
    return [path hasPrefix:prefix] && [path length] > [prefix length];
}

NSString *SLUniquePath(NSString *path, BOOL (^taken)(NSString *path))
{
    if (!taken(path)) {
        return path;
    }
    NSString *dir = [path stringByDeletingLastPathComponent];
    NSString *ext = [path pathExtension];
    NSString *base = [[path lastPathComponent] stringByDeletingPathExtension];
    for (NSUInteger n = 1; ; n++) {
        NSString *name = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n];
        if ([ext length] > 0) {
            name = [name stringByAppendingPathExtension:ext];
        }
        NSString *candidate = [dir stringByAppendingPathComponent:name];
        if (!taken(candidate)) {
            return candidate;
        }
    }
}

NSArray *SLPlanFileMoves(NSArray *tracks, NSString *folder, BOOL organize, BOOL consolidate,
                         BOOL (^exists)(NSString *path))
{
    NSMutableArray *moves = [NSMutableArray array];
    // Two songs of the same name on one album must not both be given
    // the same free name
    NSMutableSet *claimed = [NSMutableSet set];
    for (SLTrack *t in tracks) {
        NSString *path = [t path];
        if (path == nil || t.missing) {
            continue;
        }
        BOOL inside = SLPathIsInFolder(path, folder);
        if ((inside && !organize) || (!inside && !consolidate)) {
            continue;
        }
        NSString *target = SLOrganizedPath(t, folder, [path pathExtension]);
        if ([target isEqual:path]) {
            continue;
        }
        if (!exists(path)) {
            continue;
        }
        // A song's own file does not take its place: "05 Song 1.mp3"
        // stays where it is while "05 Song.mp3" belongs to another song
        target = SLUniquePath(target, ^BOOL(NSString *p) {
            return [claimed containsObject:p] || (![p isEqual:path] && exists(p));
        });
        if ([target isEqual:path]) {
            [claimed addObject:target];
            continue;
        }
        [claimed addObject:target];
        SLFileMove *move = [[SLFileMove alloc] init];
        move.track = t;
        move.from = path;
        move.to = target;
        move.copies = !inside;
        [moves addObject:move];
    }
    return moves;
}

static BOOL isAlbumPicture(NSString *name)
{
    NSString *ext = [[name pathExtension] lowercaseString];
    NSString *base = [[name stringByDeletingPathExtension] lowercaseString];
    return [@[@"jpg", @"jpeg", @"png"] containsObject:ext]
        && [@[@"cover", @"folder", @"front", @"album", @"albumart", @"albumartsmall"] containsObject:base];
}

// After a file left dir: a folder of the music folder with nothing left
// in it but the album's picture is taken away, the picture going along.
static void tidyFolder(NSFileManager *fm, NSString *dir, NSString *movedTo, NSString *folder)
{
    while (SLPathIsInFolder(dir, folder)) {
        NSArray *entries = [fm contentsOfDirectoryAtPath:dir error:NULL];
        if (entries == nil) {
            return;
        }
        for (NSString *entry in entries) {
            if (!isAlbumPicture(entry)) {
                return;
            }
        }
        for (NSString *entry in entries) {
            NSString *dest = [movedTo stringByAppendingPathComponent:entry];
            NSString *from = [dir stringByAppendingPathComponent:entry];
            if (movedTo == nil || [fm fileExistsAtPath:dest]
                || ![fm moveItemAtPath:from toPath:dest error:NULL]) {
                return;
            }
        }
        if (![fm removeItemAtPath:dir error:NULL]) {
            return;
        }
        // The artist's folder may be empty now; no picture goes there
        dir = [dir stringByDeletingLastPathComponent];
        movedTo = nil;
    }
}

NSArray *SLPerformFileMoves(NSArray *moves, NSString *folder)
{
    NSFileManager *fm = [[NSFileManager alloc] init];
    NSMutableArray *done = [NSMutableArray array];
    for (SLFileMove *move in moves) {
        NSString *dir = [move.to stringByDeletingLastPathComponent];
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]) {
            continue;
        }
        // Never over a file that turned up since planning
        if ([fm fileExistsAtPath:move.to]) {
            continue;
        }
        BOOL ok = move.copies ? [fm copyItemAtPath:move.from toPath:move.to error:NULL]
                              : [fm moveItemAtPath:move.from toPath:move.to error:NULL];
        if (!ok) {
            continue;
        }
        [done addObject:move];
        if (!move.copies) {
            tidyFolder(fm, [move.from stringByDeletingLastPathComponent], dir, folder);
        }
    }
    return done;
}

NSUInteger SLApplyFileMoves(SLLibrary *library, NSArray *done)
{
    NSUInteger count = 0;
    [library beginChanges];
    for (SLFileMove *move in done) {
        if ([library setLocation:[[NSURL fileURLWithPath:move.to] absoluteString] ofTrack:move.track]) {
            count++;
        }
    }
    [library endChanges];
    return count;
}
