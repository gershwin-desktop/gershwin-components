/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlayRules.h"
#import "SLTrack.h"

// A song counts as played once it got this close to its end
static const NSTimeInterval kPlayedMargin = 5.0;
// Passed over within this window after its start, it counts as skipped;
// before it the listener was only looking, after it he had listened
static const NSTimeInterval kSkipFrom = 2.0;
static const NSTimeInterval kSkipUntil = 20.0;

NSTimeInterval SLStartPositionOfTrack(SLTrack *track)
{
    if (track.bookmarkable && track.bookmarkTime > 0) {
        return track.bookmarkTime / 1000.0;
    }
    return MAX(0, track.startTime) / 1000.0;
}

NSTimeInterval SLEndPositionOfTrack(SLTrack *track, NSTimeInterval duration)
{
    if (duration <= 0) {
        duration = track.totalTime / 1000.0;
    }
    NSTimeInterval stop = track.stopTime / 1000.0;
    if (stop > 0 && (duration <= 0 || stop < duration)) {
        return stop;
    }
    return MAX(0, duration);
}

SLPlayOutcome SLOutcomeOfPlay(SLTrack *track, NSTimeInterval from, NSTimeInterval position,
                              NSTimeInterval duration)
{
    NSTimeInterval end = SLEndPositionOfTrack(track, duration);
    if (end <= 0) {
        return SLPlayOutcomeNone;
    }
    // A song shorter than the margin must still be heard to its end
    NSTimeInterval margin = MIN(kPlayedMargin, (end - from) / 2);
    if (position >= end - margin) {
        return SLPlayOutcomePlayed;
    }
    NSTimeInterval heard = position - from;
    if (heard >= kSkipFrom && heard < kSkipUntil) {
        return SLPlayOutcomeSkipped;
    }
    return SLPlayOutcomeNone;
}

NSInteger SLBookmarkAfterPlay(SLTrack *track, NSTimeInterval position, SLPlayOutcome outcome)
{
    if (!track.bookmarkable || outcome == SLPlayOutcomePlayed) {
        return 0;
    }
    return (NSInteger)llround(MAX(0, position) * 1000.0);
}

static NSString *groupKey(SLTrack *t, SLShuffleMode mode, NSUInteger index)
{
    NSString *lone = [NSString stringWithFormat:@"\n%lu", (unsigned long)index];
    if (mode == SLShuffleAlbums) {
        if ([t.album length] == 0) {
            return lone;
        }
        // The same album title by other artists is another album, but a
        // compilation is one album whoever sings
        NSString *artist = t.compilation ? @"" : ([t displayAlbumArtist] ?: @"");
        return [NSString stringWithFormat:@"%@\n%@", [artist lowercaseString], [t.album lowercaseString]];
    }
    if (mode == SLShuffleGroupings && [t.grouping length] > 0) {
        return [NSString stringWithFormat:@"%@\n%@", [t.album lowercaseString] ?: @"",
                                                     [t.grouping lowercaseString]];
    }
    return lone;
}

NSArray *SLShuffledOrder(NSArray *tracks, NSUInteger current, SLShuffleMode mode)
{
    NSUInteger count = [tracks count];
    if (count == 0) {
        return @[];
    }
    if (current >= count) {
        current = 0;
    }
    // The groups in the order the list first reaches them
    NSMutableArray *groups = [NSMutableArray array];
    NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < count; i++) {
        NSString *key = groupKey(tracks[i], mode, i);
        NSMutableArray *g = byKey[key];
        if (g == nil) {
            g = [NSMutableArray array];
            byKey[key] = g;
            [groups addObject:g];
        }
        [g addObject:@(i)];
    }
    NSMutableArray *first = byKey[groupKey(tracks[current], mode, current)];
    [groups removeObjectIdenticalTo:first];
    for (NSUInteger i = [groups count]; i > 1; i--) {
        [groups exchangeObjectAtIndex:i - 1 withObjectAtIndex:(NSUInteger)(random() % i)];
    }
    NSUInteger split = [first indexOfObject:@(current)];
    NSMutableArray *order = [NSMutableArray arrayWithCapacity:count];
    [order addObjectsFromArray:[first subarrayWithRange:NSMakeRange(split, [first count] - split)]];
    for (NSArray *g in groups) {
        [order addObjectsFromArray:g];
    }
    [order addObjectsFromArray:[first subarrayWithRange:NSMakeRange(0, split)]];
    return order;
}

const NSTimeInterval SLFadeLength = 1.0;
const NSTimeInterval SLLongestCrossfade = 12.0;

SLFadeLengths SLFadeLengthsFor(BOOL fades, NSTimeInterval crossfade)
{
    SLFadeLengths lengths;
    lengths.fade = fades ? SLFadeLength : 0;
    lengths.streams = lengths.fade;
    // A crossfade is its own setting: it overlaps songs whether or not
    // pausing and stopping fade, and without it songs join end to end
    lengths.crossfade = crossfade > 0 ? MIN(crossfade, SLLongestCrossfade) : 0;
    return lengths;
}

double SLFadeOutLevel(double t)
{
    if (!(t > 0)) {
        return 1.0;
    }
    if (t >= 1) {
        return 0.0;
    }
    return 1.0 - t * t * (3.0 - 2.0 * t);
}
