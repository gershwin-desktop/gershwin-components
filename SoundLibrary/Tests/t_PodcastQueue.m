/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PodcastQueue.m - Up Next, Player's shared queue of episodes: Play
 * Next and Play Later, an episode queued once, taking the next one out,
 * moving and removing, and the queue kept between launches.  Works in a
 * scratch folder. */

#import <Foundation/Foundation.h>
#include <unistd.h>
#import "Testing.h"
#import "PodcastQueue.h"
#import "PodcastEpisode.h"

static PodcastEpisode *episode(NSString *guid)
{
  PodcastEpisode *e = [[[PodcastEpisode alloc] init] autorelease];
  [e setGuid: guid];
  [e setTitle: [@"Episode " stringByAppendingString: guid]];
  [e setStreamURL: [NSString stringWithFormat: @"https://example.com/%@.mp3", guid]];
  return e;
}

/// An episode of the show at FEED, as the programs have them
static PodcastEpisode *of(PodcastEpisode *e, NSString *feed)
{
  [e setFeedURL: feed];
  return e;
}

static NSArray *queued(PodcastQueue *q)
{
  NSMutableArray *ids = [NSMutableArray array];
  for (PodcastQueueItem *item in [q items]) {
    [ids addObject: [[item episode] guid]];
  }
  return ids;
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PodcastQueue-%d", (int)getpid()]];
  NSString *file = [dir stringByAppendingPathComponent: @"Podcast Up Next.plist"];

  START_SET("up next")
    PodcastQueue *q = [[[PodcastQueue alloc] initWithFile: file] autorelease];
    PASS([q count] == 0 && [q popNext] == nil, "empty at first");
    [q addEpisode: episode(@"a") feedURL: @"https://example.com/feed" showName: @"Water Talk" next: NO];
    [q addEpisode: episode(@"b") feedURL: @"https://example.com/feed" showName: @"Water Talk" next: NO];
    [q addEpisode: episode(@"c") feedURL: @"https://example.com/other" showName: @"Star Hour" next: YES];
    PASS_EQUAL(queued(q), ([NSArray arrayWithObjects: @"c", @"a", @"b", nil]),
               "Play Later goes to the end, Play Next to the front");
    [q addEpisode: episode(@"b") feedURL: @"https://example.com/feed" showName: @"Water Talk" next: YES];
    PASS_EQUAL(queued(q), ([NSArray arrayWithObjects: @"b", @"c", @"a", nil]),
               "an episode queued again moves, it is not there twice");
    PASS([q containsEpisode: of(episode(@"a"), @"https://example.com/feed")]
         && ![q containsEpisode: of(episode(@"z"), @"https://example.com/feed")], "what is queued");
    PASS(![q containsEpisode: of(episode(@"a"), @"https://example.com/other")],
         "another show's episode of the same guid is not");
    [q moveItemAtIndex: 2 toIndex: 0];
    PASS_EQUAL(queued(q), ([NSArray arrayWithObjects: @"a", @"b", @"c", nil]), "moved to the front");
    [q moveItemAtIndex: 0 toIndex: 9];
    PASS_EQUAL(queued(q), ([NSArray arrayWithObjects: @"b", @"c", @"a", nil]), "moved past the end: last");
    PodcastQueue *drag = [[[PodcastQueue alloc] initWithFile: nil] autorelease];
    for (NSString *g in [NSArray arrayWithObjects: @"1", @"2", @"3", @"4", @"5", nil]) {
      [drag addEpisode: episode(g) feedURL: @"https://example.com/feed" showName: @"Water Talk" next: NO];
    }
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSetWithIndex: 0];
    [rows addIndex: 2];
    [drag moveItemsAtIndexes: rows toRow: 4];
    PASS_EQUAL(queued(drag), ([NSArray arrayWithObjects: @"2", @"4", @"1", @"3", @"5", nil]),
               "rows dragged down land above the row dropped on, in their order");
    [drag moveItemsAtIndexes: [NSIndexSet indexSetWithIndex: 4] toRow: 0];
    PASS_EQUAL(queued(drag), ([NSArray arrayWithObjects: @"5", @"2", @"4", @"1", @"3", nil]),
               "a row dragged to the top");
    [drag moveItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0] toRow: 5];
    PASS_EQUAL(queued(drag), ([NSArray arrayWithObjects: @"2", @"4", @"1", @"3", @"5", nil]),
               "and below the last");
    PASS([q save], "saved");

    PodcastQueue *again = [[[PodcastQueue alloc] initWithFile: file] autorelease];
    PASS_EQUAL(queued(again), ([NSArray arrayWithObjects: @"b", @"c", @"a", nil]), "kept between launches");
    PodcastQueueItem *next = [again popNext];
    PASS_EQUAL([[next episode] title], @"Episode b", "the next episode comes out");
    PASS_EQUAL([next showName], @"Water Talk", "with its show");
    PASS_EQUAL([next feedURL], @"https://example.com/feed", "and its feed");
    PASS([again count] == 2, "and is no longer queued");
    [again removeEpisode: of(episode(@"a"), @"https://example.com/feed")];
    PASS_EQUAL(queued(again), ([NSArray arrayWithObject: @"c"]), "removed");
    [again clear];
    PASS([again count] == 0, "cleared");
  END_SET("up next")

  START_SET("one Up Next for Player and SoundLibrary")
    NSString *both = [dir stringByAppendingPathComponent: @"Both Up Next.plist"];
    PodcastQueue *player = [[[PodcastQueue alloc] initWithFile: both] autorelease];
    PodcastQueue *library = [[[PodcastQueue alloc] initWithFile: both] autorelease];
    [player addEpisode: episode(@"p1") feedURL: @"https://example.com/feed" showName: @"Water Talk" next: NO];
    [player save];
    PASS([library reloadIfChanged], "the other program notices an episode queued");
    PASS_EQUAL(queued(library), [NSArray arrayWithObject: @"p1"], "and has it");
    PASS(![library reloadIfChanged], "once");
    [library addEpisode: episode(@"p2") feedURL: @"https://example.com/feed" showName: @"Water Talk" next: NO];
    [library save];
    [player popNext];
    [player save];
    PodcastQueue *fresh = [[[PodcastQueue alloc] initWithFile: both] autorelease];
    PASS_EQUAL(queued(fresh), [NSArray arrayWithObject: @"p2"],
               "an episode queued in one and one taken in the other: both count");
    PASS_EQUAL(queued(player), [NSArray arrayWithObject: @"p2"], "the saving program has it too");
    NSArray *old = [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
      [episode(@"o1") propertyList], @"Episode", @"https://example.com/feed", @"Feed", nil]];
    [old writeToFile: both atomically: YES];
    fresh = [[[PodcastQueue alloc] initWithFile: both] autorelease];
    PASS_EQUAL(queued(fresh), [NSArray arrayWithObject: @"o1"], "Up Next as kept before is read");
  END_SET("one Up Next for Player and SoundLibrary")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
