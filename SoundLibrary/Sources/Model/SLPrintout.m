/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPrintout.h"
#import "SLFormat.h"
#import "SLTrack.h"

// Character limits that keep each column clear of the next at the
// printed font size; a tab stop cannot clip text the way a table cell does.
static const NSUInteger kNameLimit = 40;
static const NSUInteger kArtistLimit = 26;
static const NSUInteger kAlbumLimit = 26;

NSArray *SLPrintoutColumnTitles(void)
{
    return @[@"", NSLocalizedString(@"Name", nil), NSLocalizedString(@"Time", nil), NSLocalizedString(@"Artist", nil), NSLocalizedString(@"Album", nil)];
}

NSString *SLPrintoutFit(NSString *text, NSUInteger limit)
{
    if (text == nil) {
        return @"";
    }
    if ([text length] <= limit || limit == 0) {
        return text;
    }
    // Never split a surrogate pair or a base letter from its accent
    NSRange keep = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, limit - 1)];
    if (NSMaxRange(keep) > limit - 1) {
        keep = [text rangeOfComposedCharacterSequenceAtIndex:limit - 1];
        keep = NSMakeRange(0, keep.location);
    }
    NSString *cut = [[text substringWithRange:keep]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [cut stringByAppendingString:@"\u2026"];
}

NSArray *SLPrintoutRows(NSArray *tracks)
{
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:[tracks count]];
    NSUInteger number = 1;
    for (SLTrack *t in tracks) {
        NSString *time = t.totalTime > 0 ? SLFormatTime(t.totalTime / 1000.0) : @"";
        [rows addObject:@[[NSString stringWithFormat:@"%lu", (unsigned long)number],
                          SLPrintoutFit(t.name, kNameLimit), time,
                          SLPrintoutFit(t.artist, kArtistLimit),
                          SLPrintoutFit(t.album, kAlbumLimit)]];
        number++;
    }
    return rows;
}

NSString *SLPrintoutTotals(NSArray *tracks)
{
    NSTimeInterval seconds = 0;
    long long bytes = 0;
    for (SLTrack *t in tracks) {
        seconds += t.totalTime / 1000.0;
        bytes += t.size;
    }
    return SLFormatStatusLine([tracks count], seconds, bytes);
}
