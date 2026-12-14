/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLEventGrouping.h"
#import "PLPhoto.h"
#import "PLFormat.h"
#include <math.h>

const NSTimeInterval PLEventGapInterval = 8 * 3600;

NSInteger PLDayNumber(NSDate *date)
{
    // The reference date, January 1, 2001, was a Monday, so day numbers
    // divided by seven give weeks from Monday to Sunday
    NSTimeInterval t = [date timeIntervalSinceReferenceDate];
    t += [[NSTimeZone defaultTimeZone] secondsFromGMTForDate:date];
    return (NSInteger)floor(t / 86400.0);
}

static NSInteger floorDivide(NSInteger a, NSInteger b)
{
    return a >= 0 ? a / b : -((-a + b - 1) / b);
}

static NSComparisonResult compareTaken(PLPhoto *a, PLPhoto *b)
{
    if (a.dateTaken && b.dateTaken) {
        NSComparisonResult r = [a.dateTaken compare:b.dateTaken];
        if (r != NSOrderedSame) {
            return r;
        }
    } else if (a.dateTaken) {
        return NSOrderedAscending;
    } else if (b.dateTaken) {
        return NSOrderedDescending;
    }
    return [[a displayTitle] compare:[b displayTitle] options:NSCaseInsensitiveSearch | NSNumericSearch];
}

NSArray *PLGroupPhotosIntoEvents(NSArray *photos, PLEventSplit split)
{
    NSArray *sorted = [photos sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return compareTaken(a, b);
    }];
    NSMutableArray *events = [NSMutableArray array];
    NSMutableArray *current = nil;
    PLPhoto *previous = nil;
    for (PLPhoto *photo in sorted) {
        BOOL starts = current == nil;
        if (!starts && split != PLEventSplitImport) {
            NSDate *a = previous.dateTaken;
            NSDate *b = photo.dateTaken;
            if ((a == nil) != (b == nil)) {
                // Photos that do not say when they were taken go together
                starts = YES;
            } else if (a != nil) {
                switch (split) {
                case PLEventSplitDay:
                    starts = PLDayNumber(a) != PLDayNumber(b);
                    break;
                case PLEventSplitWeek:
                    starts = floorDivide(PLDayNumber(a), 7) != floorDivide(PLDayNumber(b), 7);
                    break;
                case PLEventSplitGap:
                    starts = [b timeIntervalSinceDate:a] > PLEventGapInterval;
                    break;
                default:
                    break;
                }
            }
        }
        if (starts) {
            current = [NSMutableArray array];
            [events addObject:current];
        }
        [current addObject:photo];
        previous = photo;
    }
    return events;
}

NSString *PLEventNameForPhotos(NSArray *photos)
{
    NSDate *first = nil;
    NSDate *last = nil;
    NSDate *imported = nil;
    for (PLPhoto *p in photos) {
        if (p.dateTaken) {
            first = first ? [first earlierDate:p.dateTaken] : p.dateTaken;
            last = last ? [last laterDate:p.dateTaken] : p.dateTaken;
        }
        imported = imported ?: p.dateImported;
    }
    if (first == nil) {
        return imported ? [NSString stringWithFormat:NSLocalizedString(@"Imported %@", nil), PLShortDate(imported)] : NSLocalizedString(@"Untitled Event", nil);
    }
    return PLDateSpan(first, last);
}
