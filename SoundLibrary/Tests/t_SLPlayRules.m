/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPlayRules.m - where a song starts and ends (start and stop times,
 * a remembered position), when it counts as played or as skipped, and
 * songs marked to be skipped in a list.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLPlayRules.h"
#import "SLSongList.h"
#import "SLTrack.h"

static SLTrack *song(NSString *name, NSInteger ms)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.totalTime = ms;
  t.location = [@"file:///music/" stringByAppendingString: name];
  return t;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("start and end")
    SLTrack *t = song(@"a", 200000);
    PASS(SLStartPositionOfTrack(t) == 0 && SLEndPositionOfTrack(t, 0) == 200,
         "a plain song plays from its start to its end, as the library knows it");
    PASS(SLEndPositionOfTrack(t, 199.5) == 199.5, "the file's own length wins once known");
    t.startTime = 12500;
    t.stopTime = 150000;
    PASS(SLStartPositionOfTrack(t) == 12.5 && SLEndPositionOfTrack(t, 199.5) == 150,
         "start and stop times move both");
    t.stopTime = 500000;
    PASS(SLEndPositionOfTrack(t, 199.5) == 199.5, "a stop time past the end changes nothing");
    t.bookmarkTime = 60000;
    PASS(SLStartPositionOfTrack(t) == 12.5, "a position is only remembered when asked to");
    t.bookmarkable = YES;
    PASS(SLStartPositionOfTrack(t) == 60, "then the song goes on from there");
  END_SET("start and end")

  START_SET("played or skipped")
    SLTrack *t = song(@"a", 200000);
    PASS(SLOutcomeOfPlay(t, 0, 199, 200) == SLPlayOutcomePlayed, "heard to nearly the end: played");
    PASS(SLOutcomeOfPlay(t, 0, 1, 200) == SLPlayOutcomeNone, "passed over at once: not counted");
    PASS(SLOutcomeOfPlay(t, 0, 10, 200) == SLPlayOutcomeSkipped, "after a few seconds: skipped");
    PASS(SLOutcomeOfPlay(t, 0, 60, 200) == SLPlayOutcomeNone, "after a while: neither");
    PASS(SLOutcomeOfPlay(t, 100, 110, 200) == SLPlayOutcomeSkipped,
         "the seconds count from where the song started");
    t.stopTime = 90000;
    PASS(SLOutcomeOfPlay(t, 0, 88, 200) == SLPlayOutcomePlayed, "a stop time is the end");
    SLTrack *shortOne = song(@"b", 4000);
    PASS(SLOutcomeOfPlay(shortOne, 0, 0.5, 4) == SLPlayOutcomeNone
         && SLOutcomeOfPlay(shortOne, 0, 3.9, 4) == SLPlayOutcomePlayed,
         "a very short song must still be heard");
    PASS(SLOutcomeOfPlay(song(@"c", 0), 0, 10, 0) == SLPlayOutcomeNone,
         "a song of unknown length does not count");
  END_SET("played or skipped")

  START_SET("remembered positions")
    SLTrack *t = song(@"a", 200000);
    PASS(SLBookmarkAfterPlay(t, 50, SLPlayOutcomeNone) == 0, "a plain song keeps nothing");
    t.bookmarkable = YES;
    PASS(SLBookmarkAfterPlay(t, 50.25, SLPlayOutcomeNone) == 50250, "one that remembers keeps where it was left");
    PASS(SLBookmarkAfterPlay(t, 199, SLPlayOutcomePlayed) == 0, "and starts over once heard to its end");
  END_SET("remembered positions")

  START_SET("songs marked to be skipped")
    SLTrack *a = song(@"a", 1000), *b = song(@"b", 1000), *c = song(@"c", 1000);
    b.disabled = YES;
    NSArray *list = [NSArray arrayWithObjects: a, b, c, nil];
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: list chosen: a];
    PASS([[items tracks] count] == 2 && [items indexOfTrack: b] == NSNotFound,
         "playing through a list passes over them");
    items = [SLPlaybackItems itemsForTracks: list chosen: b];
    PASS([[items tracks] count] == 3 && [items indexOfTrack: b] == 1, "unless one is chosen to play");
  END_SET("songs marked to be skipped")

  [arp release];
  return 0;
}
