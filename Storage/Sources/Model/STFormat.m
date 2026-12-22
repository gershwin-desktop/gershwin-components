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
