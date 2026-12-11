/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlaylistFiles.h"
#import "SLTrack.h"

SLPlaylistFileType SLPlaylistFileTypeForPath(NSString *path)
{
    NSString *ext = [[path pathExtension] lowercaseString];
    if ([ext isEqual:@"m3u"] || [ext isEqual:@"m3u8"]) {
        return SLPlaylistFileM3U;
    }
    if ([ext isEqual:@"pls"]) {
        return SLPlaylistFilePLS;
    }
    return SLPlaylistFileUnknown;
}

static NSString *entryOfTrack(SLTrack *t)
{
    NSString *path = [t path];
    if (path) {
        return path;
    }
    NSString *location = t.location;
    if ([location hasPrefix:@"http://"] || [location hasPrefix:@"https://"]) {
        return location;
    }
    return nil;
}

// A title on one line: line breaks in tags would start a new entry
static NSString *oneLine(NSString *s)
{
    NSArray *parts = [s componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    return [parts componentsJoinedByString:@" "];
}

static NSString *titleOfTrack(SLTrack *t)
{
    NSString *name = [t displayName] ?: @"";
    return oneLine([t.artist length] > 0 ? [NSString stringWithFormat:@"%@ - %@", t.artist, name] : name);
}

NSString *SLPlaylistFileText(NSArray *tracks, SLPlaylistFileType type)
{
    NSMutableString *text = [NSMutableString string];
    NSUInteger n = 0;
    if (type == SLPlaylistFileM3U) {
        [text appendString:@"#EXTM3U\n"];
    } else {
        [text appendString:@"[playlist]\n"];
    }
    for (SLTrack *t in tracks) {
        NSString *entry = entryOfTrack(t);
        if (entry == nil) {
            continue;
        }
        n++;
        // Unknown lengths are -1 in both formats
        long seconds = t.totalTime > 0 ? (long)llround(t.totalTime / 1000.0) : -1;
        if (type == SLPlaylistFileM3U) {
            [text appendFormat:@"#EXTINF:%ld,%@\n%@\n", seconds, titleOfTrack(t), entry];
        } else {
            [text appendFormat:@"File%lu=%@\nTitle%lu=%@\nLength%lu=%ld\n",
                               (unsigned long)n, entry, (unsigned long)n, titleOfTrack(t),
                               (unsigned long)n, seconds];
        }
    }
    if (type == SLPlaylistFilePLS) {
        [text appendFormat:@"NumberOfEntries=%lu\nVersion=2\n", (unsigned long)n];
    }
    return text;
}

static NSString *resolveEntry(NSString *entry, NSString *folder)
{
    entry = [entry stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([entry length] == 0) {
        return nil;
    }
    NSString *lower = [entry lowercaseString];
    if ([lower hasPrefix:@"http://"] || [lower hasPrefix:@"https://"]) {
        return entry;
    }
    if ([lower hasPrefix:@"file:"]) {
        NSURL *url = [NSURL URLWithString:entry];
        return [url isFileURL] ? [[url path] stringByStandardizingPath] : nil;
    }
    // Written on another system: backslashes separate folders there
    if ([entry rangeOfString:@"\\"].location != NSNotFound && [entry rangeOfString:@"/"].location == NSNotFound) {
        entry = [entry stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        // A drive letter means nothing here; the rest is taken as lying
        // next to the playlist, where a copied music folder often is
        if ([entry length] > 2 && [entry characterAtIndex:1] == ':') {
            entry = [entry substringFromIndex:2];
            while ([entry hasPrefix:@"/"]) {
                entry = [entry substringFromIndex:1];
            }
        }
    }
    if (![entry hasPrefix:@"/"]) {
        if (folder == nil) {
            return nil;
        }
        entry = [folder stringByAppendingPathComponent:entry];
    }
    return [entry stringByStandardizingPath];
}

NSArray *SLPlaylistFileEntries(NSString *text, SLPlaylistFileType type, NSString *folder)
{
    NSMutableArray *entries = [NSMutableArray array];
    // A byte order mark would stick to the first line
    if ([text hasPrefix:@"\ufeff"]) {
        text = [text substringFromIndex:1];
    }
    NSArray *lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    if (type == SLPlaylistFilePLS) {
        // FileN lines may come in any order; N gives it
        NSMutableDictionary *byNumber = [NSMutableDictionary dictionary];
        for (NSString *line in lines) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location == NSNotFound) {
                continue;
            }
            NSString *key = [[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
            if (![[key lowercaseString] hasPrefix:@"file"] || [key length] < 5) {
                continue;
            }
            NSInteger number = [[key substringFromIndex:4] integerValue];
            NSString *entry = resolveEntry([line substringFromIndex:NSMaxRange(eq)], folder);
            if (number > 0 && entry) {
                byNumber[@(number)] = entry;
            }
        }
        for (NSNumber *n in [[byNumber allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            [entries addObject:byNumber[n]];
        }
        return entries;
    }
    for (NSString *line in lines) {
        if ([line hasPrefix:@"#"]) {
            continue;
        }
        NSString *entry = resolveEntry(line, folder);
        if (entry) {
            [entries addObject:entry];
        }
    }
    return entries;
}

NSString *SLReadPlaylistFile(NSString *path)
{
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data == nil) {
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return text ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}
