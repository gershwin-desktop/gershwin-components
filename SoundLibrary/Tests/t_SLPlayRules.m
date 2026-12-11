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

  START_SET("shuffling")
    NSMutableArray *list = [NSMutableArray array];
    NSArray *albums = [NSArray arrayWithObjects: @"A", @"B", @"C", @"D", @"E", nil];
    int i, a;
    for (a = 0; a < 5; a++)
      for (i = 0; i < 4; i++)
        {
          SLTrack *t = song([NSString stringWithFormat: @"%d-%d", a, i], 1000);
          t.album = [albums objectAtIndex: a];
          t.artist = @"Band";
          t.grouping = i < 2 ? @"Part One" : nil;
          [list addObject: t];
        }
    srandom(7);
    NSArray *order = SLShuffledOrder(list, 6, SLShuffleAlbums);
    NSSet *all = [NSSet setWithArray: order];
    PASS([order count] == 20 && [all count] == 20, "every song comes once");
    PASS([[order objectAtIndex: 0] intValue] == 6 && [[order objectAtIndex: 1] intValue] == 7,
         "the chosen song opens, the rest of its album follows");
    PASS([[order lastObject] intValue] == 5, "its album's earlier songs come last");
    BOOL together = YES, inListOrder = YES;
    for (i = 2; i + 4 <= 18; i += 4)
      {
        int start = [[order objectAtIndex: i] intValue];
        for (a = 1; a < 4; a++)
          {
            int n = [[order objectAtIndex: i + a] intValue];
            if (n / 4 != start / 4) together = NO;
            if (n != start + a) inListOrder = NO;
          }
      }
    PASS(together && inListOrder, "each other album plays whole and in order");
    BOOL moved = NO;
    int tries;
    for (tries = 0; tries < 10 && !moved; tries++)
      {
        NSArray *o = SLShuffledOrder(list, 0, SLShuffleAlbums);
        if ([[o objectAtIndex: 4] intValue] != 4) moved = YES;
      }
    PASS(moved, "the albums do come in another order");

    order = SLShuffledOrder(list, 0, SLShuffleGroupings);
    PASS([[order objectAtIndex: 0] intValue] == 0 && [[order objectAtIndex: 1] intValue] == 1,
         "by grouping, a grouping's songs stay together");
    PASS([[NSSet setWithArray: order] count] == 20, "and the songs without one each go alone");
    order = SLShuffledOrder(list, 3, SLShuffleSongs);
    PASS([[order objectAtIndex: 0] intValue] == 3 && [order count] == 20, "by song, each on its own");
    PASS([SLShuffledOrder([NSArray array], 0, SLShuffleAlbums) count] == 0, "no songs, no order");
  END_SET("shuffling")

  START_SET("fading and crossfading")
    SLFadeLengths l = SLFadeLengthsFor(YES, 0);
    PASS(l.fade == 1.0 && l.streams == 1.0, "fading on: pause, stop, resume and streams fade a second");
    PASS(l.crossfade == 0, "and without a crossfade songs join end to end");
    l = SLFadeLengthsFor(NO, 0);
    PASS(l.fade == 0 && l.streams == 0 && l.crossfade == 0, "fading off: everything at once");
    l = SLFadeLengthsFor(YES, 6);
    PASS(l.fade == 1.0 && l.crossfade == 6, "a crossfade overlaps songs by its own length");
    l = SLFadeLengthsFor(NO, 6);
    PASS(l.fade == 0 && l.streams == 0 && l.crossfade == 6,
         "and does so with fading off, while pausing stops at once");
    PASS(SLFadeLengthsFor(YES, 99).crossfade == SLLongestCrossfade, "no longer than the longest");
    PASS(SLFadeLengthsFor(YES, -3).crossfade == 0, "nonsense is none");

    PASS(SLFadeOutLevel(0) == 1.0 && SLFadeOutLevel(1) == 0.0, "a fade out runs from full to silent");
    PASS(SLFadeOutLevel(0.5) == 0.5, "half way at half time");
    PASS(SLFadeOutLevel(0.1) > 0.95 && SLFadeOutLevel(0.9) < 0.05, "starting and ending gently");
    PASS(SLFadeOutLevel(-1) == 1.0 && SLFadeOutLevel(2) == 0.0, "clamped outside");
  END_SET("fading and crossfading")

  [arp release];
  return 0;
}
