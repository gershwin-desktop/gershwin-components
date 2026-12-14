/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLFormat.h"

static NSArray *shortMonths(void)
{
    return @[NSLocalizedString(@"Jan", nil), NSLocalizedString(@"Feb", nil), NSLocalizedString(@"Mar", nil),
             NSLocalizedString(@"Apr", nil), NSLocalizedString(@"May", nil), NSLocalizedString(@"Jun", nil),
             NSLocalizedString(@"Jul", nil), NSLocalizedString(@"Aug", nil), NSLocalizedString(@"Sep", nil),
             NSLocalizedString(@"Oct", nil), NSLocalizedString(@"Nov", nil), NSLocalizedString(@"Dec", nil)];
}

static NSArray *longMonths(void)
{
    return @[NSLocalizedString(@"January", nil), NSLocalizedString(@"February", nil),
             NSLocalizedString(@"March", nil), NSLocalizedString(@"April", nil),
             NSLocalizedString(@"May", nil), NSLocalizedString(@"June", nil),
             NSLocalizedString(@"July", nil), NSLocalizedString(@"August", nil),
             NSLocalizedString(@"September", nil), NSLocalizedString(@"October", nil),
             NSLocalizedString(@"November", nil), NSLocalizedString(@"December", nil)];
}

static NSDateComponents *partsOf(NSDate *date)
{
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
    [c setTimeZone:[NSTimeZone defaultTimeZone]];
    return [c components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit | NSHourCalendarUnit
                         | NSMinuteCalendarUnit
                fromDate:date];
}

NSString *PLGroupedNumber(NSUInteger n)
{
    // Fixed separators: the counts read the same in every locale the
    // rest of the program's English text is shown in
    NSString *digits = [NSString stringWithFormat:@"%lu", (unsigned long)n];
    NSMutableString *out = [NSMutableString string];
    NSUInteger len = [digits length];
    NSUInteger i;
    for (i = 0; i < len; i++) {
        if (i > 0 && (len - i) % 3 == 0) {
            [out appendString:@","];
        }
        [out appendFormat:@"%C", [digits characterAtIndex:i]];
    }
    return out;
}

NSString *PLPhotoCount(NSUInteger count)
{
    return count == 1 ? NSLocalizedString(@"1 photo", nil) : [NSString stringWithFormat:NSLocalizedString(@"%@ photos", nil), PLGroupedNumber(count)];
}

NSString *PLEventCount(NSUInteger count)
{
    return count == 1 ? NSLocalizedString(@"1 event", nil) : [NSString stringWithFormat:NSLocalizedString(@"%@ events", nil), PLGroupedNumber(count)];
}

NSString *PLByteSize(long long bytes)
{
    if (bytes < 1024) {
        return [NSString stringWithFormat:NSLocalizedString(@"%lld bytes", nil), bytes];
    }
    double kb = bytes / 1024.0;
    if (kb < 1000) {
        return [NSString stringWithFormat:NSLocalizedString(@"%.0f KB", nil), kb];
    }
    double mb = kb / 1024.0;
    if (mb < 1000) {
        return [NSString stringWithFormat:NSLocalizedString(@"%.1f MB", nil), mb];
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%.2f GB", nil), mb / 1024.0];
}

NSString *PLShortDate(NSDate *date)
{
    if (date == nil) {
        return @"";
    }
    NSDateComponents *c = partsOf(date);
    return [NSString stringWithFormat:NSLocalizedString(@"%@ %ld, %ld", nil), shortMonths()[[c month] - 1], (long)[c day], (long)[c year]];
}

NSString *PLLongDate(NSDate *date)
{
    if (date == nil) {
        return @"";
    }
    NSDateComponents *c = partsOf(date);
    return [NSString stringWithFormat:NSLocalizedString(@"%@ %ld, %ld at %02ld:%02ld", nil), longMonths()[[c month] - 1], (long)[c day],
                                      (long)[c year], (long)[c hour], (long)[c minute]];
}

NSString *PLDateSpan(NSDate *start, NSDate *end)
{
    if (start == nil) {
        return @"";
    }
    if (end == nil) {
        return PLShortDate(start);
    }
    NSDateComponents *a = partsOf(start);
    NSDateComponents *b = partsOf(end);
    NSString *ma = shortMonths()[[a month] - 1];
    NSString *mb = shortMonths()[[b month] - 1];
    if ([a year] != [b year]) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ - %@", nil), PLShortDate(start), PLShortDate(end)];
    }
    if ([a month] != [b month]) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ %ld - %@ %ld, %ld", nil), ma, (long)[a day], mb, (long)[b day],
                                          (long)[b year]];
    }
    if ([a day] != [b day]) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ %ld - %ld, %ld", nil), ma, (long)[a day], (long)[b day], (long)[b year]];
    }
    return PLShortDate(start);
}

NSString *PLPixelSize(NSInteger width, NSInteger height)
{
    return [NSString stringWithFormat:@"%ld x %ld", (long)width, (long)height];
}
