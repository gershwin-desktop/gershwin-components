/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastListening.m - the shared rules of listening to episodes: the
 * keys of the playback memory, where skips land, when an episode counts
 * as heard, where it goes on, and the chapters around a time. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PodcastListening.h"
#import "PodcastEpisode.h"
#import "PodcastChapter.h"
#import "PlayerResumeStore.h"

static PodcastChapter *chapter(NSString *title, NSTimeInterval start)
{
  return [[[PodcastChapter alloc] initWithTitle: title startTime: start] autorelease];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("keys")
    PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
    PASS(PodcastResumeKey(e) == nil, "nothing to know an episode by");
    [e setStreamURL: @"https://example.com/ep1.mp3"];
    PASS_EQUAL(PodcastResumeKey(e), @"https://example.com/ep1.mp3", "the enclosure address");
    [e setGuid: @"abc-123"];
    PASS_EQUAL(PodcastResumeKey(e), @"podcast:abc-123", "the guid wins");
    PASS_EQUAL(PodcastShowSpeedKey(@"https://example.com/feed"), @"podcast-show:https://example.com/feed",
               "a show's speed");
  END_SET("keys")

  START_SET("skips")
    PASS(PodcastSkipTarget(100, -PodcastSkipBackSeconds, 600) == 85, "back 15 seconds");
    PASS(PodcastSkipTarget(10, -PodcastSkipBackSeconds, 600) == 0, "not before the start");
    PASS(PodcastSkipTarget(100, PodcastSkipForwardSeconds, 600) == 130, "forward 30 seconds");
    PASS(PodcastSkipTarget(590, PodcastSkipForwardSeconds, 600) == 599, "short of the end");
    PASS(PodcastSkipTarget(590, PodcastSkipForwardSeconds, 0) == 620, "a length not known");
  END_SET("skips")

  START_SET("heard")
    PASS(!PodcastPositionCountsAsPlayed(100, 3600), "in the middle");
    PASS(PodcastPositionCountsAsPlayed(3575, 3600), "in the last 30 seconds");
    PASS(PodcastPositionCountsAsPlayed(29500, 30000), "in the last 2 percent of a long one");
    PASS(!PodcastPositionCountsAsPlayed(10, 0), "a length not known");
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: nil] autorelease];
    NSDate *then = [NSDate dateWithTimeIntervalSinceReferenceDate: 1000000];
    PASS(PodcastResumePosition(store, @"podcast:x", 600, then) == 0, "nothing remembered: the start");
    [store setPosition: 200 forKey: @"podcast:x" atDate: then];
    PASS(PodcastResumePosition(store, @"podcast:x", 600, [then dateByAddingTimeInterval: 10]) == 200,
         "where it was left");
    PASS(PodcastResumePosition(store, @"podcast:x", 600, [then dateByAddingTimeInterval: 3600]) == 195,
         "a little earlier after a long pause");
    [store setPosition: 590 forKey: @"podcast:x" atDate: then];
    PASS(PodcastResumePosition(store, @"podcast:x", 600, then) == 0, "heard to its end: from the start");
  END_SET("heard")

  START_SET("chapters")
    NSArray *chapters = [NSArray arrayWithObjects: chapter(@"Two", 60), chapter(@"One", 0),
                                                   chapter(@"Three", 120), nil];
    PASS(PodcastChapterIndexAtTime(chapters, 70) == 0, "the chapter that plays (by its place in the list)");
    PASS(PodcastChapterIndexAtTime(chapters, 5) == 1, "chapters in any order");
    PASS(PodcastChapterIndexAtTime([NSArray array], 5) == NSNotFound, "no chapters");
    PASS(PodcastChapterIndexAtTime([NSArray arrayWithObject: chapter(@"Late", 30)], 5) == NSNotFound,
         "before the first");
    PASS(PodcastNextChapterStart(chapters, 70) == 120, "the next chapter");
    PASS(PodcastNextChapterStart(chapters, 130) == -1, "none after the last");
    PASS(PodcastPreviousChapterStart(chapters, 70) == 60, "back to the start of this one");
    PASS(PodcastPreviousChapterStart(chapters, 61) == 0, "or the one before, just after it began");
    PASS(PodcastPreviousChapterStart(chapters, 1) == 0, "the first stays the first");
    PASS(PodcastPreviousChapterStart([NSArray array], 70) == -1, "no chapters");
  END_SET("chapters")

  [arp release];
  return 0;
}
