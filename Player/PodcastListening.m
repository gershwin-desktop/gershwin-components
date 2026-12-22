/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PodcastListening.h"
#import "PodcastEpisode.h"
#import "PodcastChapter.h"
#import "PlayerResumeStore.h"

const NSTimeInterval PodcastSkipBackSeconds = 15;
const NSTimeInterval PodcastSkipForwardSeconds = 30;

/// A chapter that began this recently counts as just started
static const NSTimeInterval kChapterRestartGrace = 3;

static NSString *legacyResumeKey(PodcastEpisode *episode)
{
    if ([[episode guid] length] > 0) {
        return [@"podcast:" stringByAppendingString:[episode guid]];
    }
    return [[episode streamURL] length] > 0 ? [episode streamURL] : nil;
}

void PodcastMigrateResumeMemory(PlayerResumeStore *store, PodcastEpisode *episode)
{
    NSString *key = PodcastResumeKey(episode);
    NSString *old = legacyResumeKey(episode);
    if (key == nil || old == nil || [key isEqualToString:old] || [store hasPositionForKey:key]) {
        return;
    }
    // Asked of every row a list shows: only what is cheap to ask first
    if (![store hasPositionForKey:old] && [store speedForKey:old] == 1.0f && [[store bookmarksForKey:old] count] == 0) {
        return;
    }
    if ([store hasPositionForKey:old]) {
        [store setPosition:[store positionForKey:old] forKey:key
                    atDate:[store dateOfPositionForKey:old] ?: [NSDate date]];
    }
    if ([store speedForKey:old] != 1.0f) {
        [store setSpeed:[store speedForKey:old] forKey:key];
    }
    for (PlayerBookmark *b in [store bookmarksForKey:old]) {
        [store addBookmarkAtTime:[b time] note:[b note] forKey:key];
    }
    [store forgetKey:old];
}

NSString *PodcastResumeKey(PodcastEpisode *episode)
{
    if ([[episode feedURL] length] > 0 && [episode identifier]) {
        return [@"podcast:" stringByAppendingString:[episode identifier]];
    }
    if ([[episode guid] length] > 0) {
        return [@"podcast:" stringByAppendingString:[episode guid]];
    }
    return [[episode streamURL] length] > 0 ? [episode streamURL] : nil;
}

NSString *PodcastShowSpeedKey(NSString *feedURL)
{
    return [@"podcast-show:" stringByAppendingString:feedURL ?: @""];
}

NSTimeInterval PodcastSkipTarget(NSTimeInterval position, NSTimeInterval delta, NSTimeInterval duration)
{
    NSTimeInterval target = position + delta;
    if (duration > 0 && target > duration - 1) {
        // Landing on the end would finish the episode by accident
        target = MAX(duration - 1, 0);
    }
    return target < 0 ? 0 : target;
}

BOOL PodcastPositionCountsAsPlayed(NSTimeInterval position, NSTimeInterval duration)
{
    if (duration <= 0) {
        return NO;
    }
    NSTimeInterval left = duration - position;
    // Outros and credits are rarely listened to
    return left <= 30 || left <= duration * 0.02;
}

NSTimeInterval PodcastResumePosition(PlayerResumeStore *store, NSString *key,
                                     NSTimeInterval duration, NSDate *now)
{
    if (key == nil || ![store hasPositionForKey:key]) {
        return 0;
    }
    if (PodcastPositionCountsAsPlayed([store positionForKey:key], duration)) {
        return 0;
    }
    return [store resumePositionForKey:key atDate:now];
}

NSUInteger PodcastChapterIndexAtTime(NSArray *chapters, NSTimeInterval time)
{
    NSUInteger found = NSNotFound;
    NSTimeInterval best = -1;
    NSUInteger i = 0;
    for (PodcastChapter *c in chapters) {
        NSTimeInterval start = [c startTime];
        if (start <= time && start > best) {
            best = start;
            found = i;
        }
        i++;
    }
    return found;
}

NSTimeInterval PodcastPreviousChapterStart(NSArray *chapters, NSTimeInterval time)
{
    if ([chapters count] == 0) {
        return -1;
    }
    NSUInteger current = PodcastChapterIndexAtTime(chapters, time);
    if (current == NSNotFound) {
        return 0;
    }
    NSTimeInterval start = [[chapters objectAtIndex:current] startTime];
    if (time - start >= kChapterRestartGrace) {
        return start;
    }
    NSUInteger before = PodcastChapterIndexAtTime(chapters, start - 0.001);
    return before == NSNotFound ? start : [[chapters objectAtIndex:before] startTime];
}

NSTimeInterval PodcastNextChapterStart(NSArray *chapters, NSTimeInterval time)
{
    NSTimeInterval next = -1;
    for (PodcastChapter *c in chapters) {
        NSTimeInterval start = [c startTime];
        if (start > time + 0.001 && (next < 0 || start < next)) {
            next = start;
        }
    }
    return next;
}
