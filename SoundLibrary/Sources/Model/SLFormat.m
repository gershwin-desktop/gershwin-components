/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLFormat.h"
#include <math.h>

NSString *SLFormatInteger(long long n)
{
    BOOL negative = n < 0;
    unsigned long long u = negative ? (unsigned long long)(-n) : (unsigned long long)n;
    NSString *digits = [NSString stringWithFormat:@"%llu", u];
    NSMutableString *out = [NSMutableString string];
    NSUInteger len = [digits length];
    NSUInteger i;
    for (i = 0; i < len; i++) {
        if (i > 0 && (len - i) % 3 == 0) {
            [out appendString:@","];
        }
        [out appendString:[digits substringWithRange:NSMakeRange(i, 1)]];
    }
    return negative ? [@"-" stringByAppendingString:out] : out;
}

NSString *SLFormatSongCount(NSUInteger count)
{
    return [NSString stringWithFormat:count == 1 ? NSLocalizedString(@"%@ song", nil) : NSLocalizedString(@"%@ songs", nil),
                                      SLFormatInteger((long long)count)];
}

NSString *SLFormatTime(NSTimeInterval seconds)
{
    long total = seconds > 0 ? (long)floor(seconds) : 0;
    long h = total / 3600;
    long m = (total % 3600) / 60;
    long s = total % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld", h, m, s];
    }
    return [NSString stringWithFormat:@"%ld:%02ld", m, s];
}

static NSString *oneDecimal(double value, NSString *singular, NSString *plural)
{
    NSString *number = [NSString stringWithFormat:@"%.1f", value];
    if ([number hasSuffix:@".0"]) {
        number = [number substringToIndex:[number length] - 2];
    }
    return [NSString stringWithFormat:[number isEqual:@"1"] ? singular : plural, number];
}

NSString *SLFormatTotalTime(NSTimeInterval seconds)
{
    if (seconds < 3600) {
        return oneDecimal(seconds / 60.0, NSLocalizedString(@"%@ minute", nil), NSLocalizedString(@"%@ minutes", nil));
    }
    if (seconds < 86400) {
        return oneDecimal(seconds / 3600.0, NSLocalizedString(@"%@ hour", nil), NSLocalizedString(@"%@ hours", nil));
    }
    return oneDecimal(seconds / 86400.0, NSLocalizedString(@"%@ day", nil), NSLocalizedString(@"%@ days", nil));
}

NSString *SLFormatSize(long long bytes)
{
    double kb = bytes / 1024.0;
    if (kb < 1024) {
        return [NSString stringWithFormat:NSLocalizedString(@"%.0f KB", nil), ceil(kb)];
    }
    double mb = kb / 1024.0;
    if (mb < 1024) {
        return [NSString stringWithFormat:NSLocalizedString(@"%.1f MB", nil), mb];
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%.1f GB", nil), mb / 1024.0];
}

NSString *SLFormatStatusLine(NSUInteger count, NSTimeInterval seconds, long long bytes)
{
    if (count == 0) {
        return @"";
    }
    return [NSString stringWithFormat:@"%@, %@, %@", SLFormatSongCount(count),
                                      SLFormatTotalTime(seconds), SLFormatSize(bytes)];
}

NSTimeInterval SLParseTime(NSString *text)
{
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([t length] == 0) {
        return -1;
    }
    NSArray *parts = [t componentsSeparatedByString:@":"];
    if ([parts count] > 3) {
        return -1;
    }
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
    double seconds = 0;
    NSUInteger i;
    for (i = 0; i < [parts count]; i++) {
        NSString *p = parts[i];
        BOOL last = i == [parts count] - 1;
        if ([p length] == 0 || [[p stringByTrimmingCharactersInSet:digits] length] > 0
            || (!last && [p rangeOfString:@"."].location != NSNotFound)
            || [[p componentsSeparatedByString:@"."] count] > 2) {
            return -1;
        }
        // Minutes and seconds after the first part stay below 60
        if (i > 0 && [p doubleValue] >= 60) {
            return -1;
        }
        seconds = seconds * 60 + [p doubleValue];
    }
    return seconds;
}
