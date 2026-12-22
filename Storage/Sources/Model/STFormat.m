/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STFormat.h"

#include <math.h>
#include <string.h>

NSString *STFormatSizeWith(uint64_t bytes, NSString *bytesWord, NSString *oneByte,
                           NSString *separator)
{
    if (bytes < 1000) {
        return [NSString stringWithFormat:@"%llu %@", (unsigned long long)bytes,
                                          bytes == 1 ? oneByte : bytesWord];
    }
    static NSString *const units[] = { @"KB", @"MB", @"GB", @"TB", @"PB", @"EB" };
    double value = (double)bytes / 1000.0;
    int unit = 0;
    while (value >= 1000.0 && unit < 5) {
        value /= 1000.0;
        unit++;
    }
    /* One decimal below ten, none above; rounding may carry into the
     * next unit (999.6 KB is 1 MB). */
    for (;;) {
        double shown = value < 10.0 ? round(value * 10.0) / 10.0 : round(value);
        if (shown >= 1000.0 && unit < 5) {
            value /= 1000.0;
            unit++;
            continue;
        }
        long tenths = lround(shown * 10.0);
        if (shown < 10.0 && tenths % 10 != 0) {
            return [NSString stringWithFormat:@"%ld%@%ld %@", tenths / 10, separator, tenths % 10,
                                              units[unit]];
        }
        return [NSString stringWithFormat:@"%ld %@", lround(shown), units[unit]];
    }
}

NSString *STFormatSize(uint64_t bytes)
{
    return STFormatSizeWith(bytes, NSLocalizedString(@"bytes", @"unit of sizes below 1 KB"),
                            NSLocalizedString(@"byte", @"unit of the size 1"),
                            NSLocalizedString(@".", @"decimal separator"));
}

NSString *STNameFromBytes(const char *bytes, size_t length)
{
    NSString *name = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
    if (name == nil) {
        /* Latin-1 maps every byte to a character, so nothing is lost */
        name = [[NSString alloc] initWithBytes:bytes length:length encoding:NSISOLatin1StringEncoding];
    }
    return name ?: @"";
}

NSString *STPathFromBytes(const char *bytes, size_t length)
{
    NSString *path = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:bytes length:length];
    if (path == nil) {
        return nil;
    }
    const char *back = [path fileSystemRepresentation];
    if (back == NULL || strlen(back) != length || memcmp(back, bytes, length) != 0) {
        return nil;
    }
    return path;
}

NSLocale *STDisplayLocale(NSString *language, NSLocale *user)
{
    NSString *spoken = [user objectForKey:NSLocaleLanguageCode];
    if (user != nil && (language == nil || [spoken isEqual:language])) {
        return user;
    }
    return [[NSLocale alloc] initWithLocaleIdentifier:language];
}

NSString *STFormatDateIn(NSDate *date, NSLocale *locale)
{
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setLocale:locale];
    [formatter setDateStyle:NSDateFormatterMediumStyle];
    [formatter setTimeStyle:NSDateFormatterNoStyle];
    return [formatter stringFromDate:date] ?: @"";
}

NSString *STSingleLine(NSString *name)
{
    NSCharacterSet *breaks = [NSCharacterSet controlCharacterSet];
    if ([name rangeOfCharacterFromSet:breaks].location == NSNotFound) {
        return name;
    }
    NSMutableString *line = [name mutableCopy];
    NSUInteger i;
    for (i = 0; i < [line length]; i++) {
        if ([breaks characterIsMember:[line characterAtIndex:i]]) {
            [line replaceCharactersInRange:NSMakeRange(i, 1) withString:@" "];
        }
    }
    return line;
}

/* The first "keep" characters' worth of text from both ends around
 * "...", never splitting a character made of several code units. */
static NSString *middleCut(NSString *text, NSUInteger keep)
{
    NSUInteger length = [text length];
    NSUInteger head = (keep + 1) / 2, tail = keep / 2;
    if (head > 0) {
        head = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:head - 1]);
    }
    NSUInteger from = length - tail;
    if (tail > 0 && from < length) {
        from = [text rangeOfComposedCharacterSequenceAtIndex:from].location;
    }
    if (from < head) {
        from = head;
    }
    return [NSString stringWithFormat:@"%@...%@", [text substringToIndex:head], [text substringFromIndex:from]];
}

NSString *STTruncateMiddle(NSString *text, CGFloat width, CGFloat (^measure)(NSString *text))
{
    if (measure(text) <= width) {
        return text;
    }
    /* the most characters that fit, found by halving */
    NSUInteger low = 0, high = [text length] > 0 ? [text length] - 1 : 0;
    while (low < high) {
        NSUInteger mid = (low + high + 1) / 2;
        if (measure(middleCut(text, mid)) <= width) {
            low = mid;
        } else {
            high = mid - 1;
        }
    }
    return middleCut(text, low);
}

NSString *STAbsolutePath(NSString *path, NSString *current)
{
    if ([path hasPrefix:@"~"]) {
        path = [path stringByExpandingTildeInPath];
    }
    if (![path hasPrefix:@"/"]) {
        path = [NSString stringWithFormat:@"%@/%@", current ?: @"/", path];
    }
    /* by the names alone, as the shell does, so a link's own name stays */
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if ([part length] == 0 || [part isEqual:@"."]) {
            continue;
        }
        if ([part isEqual:@".."]) {
            if ([parts count] > 0) {
                [parts removeLastObject];
            }
            continue;
        }
        [parts addObject:part];
    }
    return [@"/" stringByAppendingString:[parts componentsJoinedByString:@"/"]];
}

NSString *STTitleForFolder(NSString *path)
{
    if ([path isEqual:@"/"]) {
        return NSLocalizedString(@"System Disk", @"the disk mounted at /");
    }
    if ([path isEqual:@"/home"] || [path isEqual:@"/usr/home"]) {
        return NSLocalizedString(@"Home Disk", @"the disk mounted at /home");
    }
    return [path lastPathComponent];
}
