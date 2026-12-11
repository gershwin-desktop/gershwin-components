/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPlayOrder.m - songs play in the order of the list as it is sorted,
 * from the one chosen, with shuffle and the three repeat modes, through
 * Player's playback engine with a fake media player.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PlayerSession.h"
#import "SLSongList.h"
#import "SLTrack.h"

/* Plays whatever it is given at once; -finish ends the song. */
@interface InstantMedia : NSObject <MediaPlayback>
{
@public
  id<StreamPlayerDelegate> delegate;
  NSString *url;
  BOOL playing;
}
- (void)finish;
@end

@implementation InstantMedia
- (void)setDelegate:(id<StreamPlayerDelegate>)d { delegate = d; }
- (id<StreamPlayerDelegate>)delegate { return delegate; }
- (void)playURL:(NSString *)u
{
  ASSIGN(url, u);
  playing = YES;
  [delegate streamPlayerDidStartPlaying: (StreamPlayer *)self];
}
- (BOOL)isConnecting { return NO; }
- (void)play { playing = YES; }
- (void)pause { }
- (void)stop { playing = NO; }
- (void)close { playing = NO; DESTROY(url); }
- (void)seekToTime:(NSTimeInterval)t { }
- (NSTimeInterval)currentTime { return 0; }
- (NSTimeInterval)duration { return url ? 100 : 0; }
- (BOOL)isPlaying { return playing; }
- (BOOL)hasVideo { return NO; }
- (float)volume { return 1; }
- (void)setVolume:(float)v { }
- (BOOL)muted { return NO; }
- (void)setMuted:(BOOL)m { }
- (float)fadeGain { return 1; }
- (void)setFadeGain:(float)g { }
- (void)fadeToGain:(float)g duration:(NSTimeInterval)d { }
- (void)finish
{
  playing = NO;
  [delegate streamPlayerDidStop: (StreamPlayer *)self];
}
@end

static SLTrack *song(NSString *name, NSInteger number)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = @"Band";
  t.album = @"Album";
  t.trackNumber = number;
  [t setPath: [NSString stringWithFormat: @"/m/%@.mp3", name]];
  return t;
}

static NSString *nameOf(NSString *url)
{
  return [[url lastPathComponent] stringByDeletingPathExtension];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *songs = @[song(@"c", 3), song(@"a", 1), song(@"d", 4), song(@"b", 2)];

  START_SET("the list's order")
    InstantMedia *m = [[InstantMedia new] autorelease];
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    [s setFadeDuration: 0];
    NSArray *byTrack = SLSortTracks(songs, @"trackNumber", YES);
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: byTrack];
    [s playItems: [items items] fromIndex: [items indexOfTrack: [songs objectAtIndex: 3]]];
    PASS_EQUAL(nameOf(m->url), @"b", "the chosen song plays");
    [m finish];
    PASS_EQUAL(nameOf(m->url), @"c", "then the next in the sorted list");
    [m finish];
    [m finish];
    PASS([s state] == PlayerPlaybackStopped, "and the list stops at its end");

    NSArray *byName = SLSortTracks(songs, @"name", NO);
    items = [SLPlaybackItems itemsForTracks: byName];
    [s playItems: [items items] fromIndex: 0];
    PASS_EQUAL(nameOf(m->url), @"d", "sorted the other way, the list plays that way");
    [m finish];
    PASS_EQUAL(nameOf(m->url), @"c", "on down");
    [s previous];
    PASS_EQUAL(nameOf(m->url), @"d", "previous goes back along it");
  END_SET("the list's order")

  START_SET("repeat")
    InstantMedia *m = [[InstantMedia new] autorelease];
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    [s setFadeDuration: 0];
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: SLSortTracks(songs, @"name", YES)];
    [[s playlist] setRepeat: YES];
    [s playItems: [items items] fromIndex: 3];
    [m finish];
    PASS_EQUAL(nameOf(m->url), @"a", "repeat all: after the last comes the first");
    [[s playlist] setRepeatOne: YES];
    [m finish];
    PASS_EQUAL(nameOf(m->url), @"a", "repeat one: the song plays again");
    [m finish];
    PASS_EQUAL(nameOf(m->url), @"a", "and again");
    [s next];
    PASS_EQUAL(nameOf(m->url), @"b", "next still moves on");
    [[s playlist] setRepeatOne: NO];
    [[s playlist] setRepeat: NO];
    [m finish];
    [m finish];
    [m finish];
    PASS([s state] == PlayerPlaybackStopped, "repeat off: the list ends");
  END_SET("repeat")

  START_SET("shuffle")
    InstantMedia *m = [[InstantMedia new] autorelease];
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    [s setFadeDuration: 0];
    NSMutableArray *many = [NSMutableArray array];
    int i;
    for (i = 0; i < 12; i++)
      {
        [many addObject: song([NSString stringWithFormat: @"s%02d", i], i)];
      }
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: many];
    [[s playlist] setShuffle: YES];
    [s playItems: [items items] fromIndex: 5];
    PASS_EQUAL(nameOf(m->url), @"s05", "the chosen song first");
    NSMutableArray *heard = [NSMutableArray arrayWithObject: nameOf(m->url)];
    while ([s state] == PlayerPlaybackPlaying && [heard count] < 30)
      {
        [m finish];
        if ([s state] == PlayerPlaybackPlaying)
          {
            [heard addObject: nameOf(m->url)];
          }
      }
    PASS([heard count] == 12 && [[NSSet setWithArray: heard] count] == 12,
         "then every song once, in some order");
    NSArray *sortedHeard = [heard sortedArrayUsingSelector: @selector(compare:)];
    PASS(![heard isEqual: sortedHeard], "not the list's order (%s)",
         [[heard componentsJoinedByString: @" "] UTF8String]);
  END_SET("shuffle")

  START_SET("songs queued to come up")
    InstantMedia *m = [[InstantMedia new] autorelease];
    PlayerSession *s = [[[PlayerSession alloc] initWithMedia: m] autorelease];
    [s setFadeDuration: 0];
    NSMutableArray *list = [NSMutableArray array];
    int i;
    for (i = 0; i < 5; i++)
      {
        [list addObject: song([NSString stringWithFormat: @"q%d", i], i)];
      }
    SLTrack *other = song(@"x", 9), *another = song(@"y", 10);
    SLPlaybackItems *items = [SLPlaybackItems itemsForTracks: list];
    [s playItems: [items items] fromIndex: 0];
    NSUInteger anchor = SLQueueTracks([s playlist], items, [NSArray arrayWithObject: [list objectAtIndex: 3]],
                                      NO, NSNotFound);
    NSArray *upcoming = SLUpcomingTracks([s playlist], items);
    PASS([upcoming count] == 4 && [upcoming objectAtIndex: 0] == [list objectAtIndex: 3],
         "a song of the list added to come up comes next, and only once");
    anchor = SLQueueTracks([s playlist], items, [NSArray arrayWithObjects: other, another, nil], NO, anchor);
    upcoming = SLUpcomingTracks([s playlist], items);
    PASS([upcoming count] == 6 && [upcoming objectAtIndex: 1] == other
         && [upcoming objectAtIndex: 2] == another,
         "songs from elsewhere join after the ones queued before, in order");
    anchor = SLQueueTracks([s playlist], items, [NSArray arrayWithObject: [list objectAtIndex: 4]], YES, anchor);
    upcoming = SLUpcomingTracks([s playlist], items);
    PASS([upcoming objectAtIndex: 0] == [list objectAtIndex: 4] && [upcoming objectAtIndex: 3] == another,
         "play next goes before them all");
    anchor = SLQueueTracks([s playlist], items, [NSArray arrayWithObject: [list objectAtIndex: 1]], NO, anchor);
    upcoming = SLUpcomingTracks([s playlist], items);
    PASS([upcoming objectAtIndex: 4] == [list objectAtIndex: 1],
         "and the queue still ends after the songs added to come up");
    SLQueueTracks([s playlist], items, [NSArray arrayWithObject: [list objectAtIndex: 0]], YES, anchor);
    PASS([SLUpcomingTracks([s playlist], items) count] == 6, "the song that plays is not queued");
    NSMutableArray *heard = [NSMutableArray array];
    while ([s state] == PlayerPlaybackPlaying && [heard count] < 10)
      {
        [m finish];
        if ([s state] == PlayerPlaybackPlaying)
          {
            [heard addObject: nameOf(m->url)];
          }
      }
    PASS_EQUAL([heard componentsJoinedByString: @" "], @"q4 q3 x y q1 q2",
               "and they play in that order, the rest of the list after them");
  END_SET("songs queued to come up")

  [arp release];
  return 0;
}
