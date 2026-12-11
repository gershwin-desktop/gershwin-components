/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLCovers.m - what the grid and Album Flow show.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLCovers.h"
#import "SLSongList.h"
#import "Podcast.h"
#import "RadioStation.h"

@interface TGroup : NSObject
@property (nonatomic, retain) NSArray *tracks;
@property (nonatomic, assign) NSUInteger need;
@end
@implementation TGroup
@synthesize tracks, need;
- (void)dealloc
{
  [tracks release];
  [super dealloc];
}
@end

static TGroup *group(NSUInteger songs, NSUInteger need)
{
  TGroup *g = [[TGroup new] autorelease];
  NSMutableArray *a = [NSMutableArray array];
  NSUInteger i;
  for (i = 0; i < songs; i++) {
    [a addObject: [NSString stringWithFormat: @"song %lu", (unsigned long)i]];
  }
  g.tracks = a;
  g.need = need;
  return g;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("thumbnail sizes")
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(1000, 1000), 256), NSMakeSize(256, 256)),
         "a large square picture shrinks to the limit");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(1200, 600), 256), NSMakeSize(256, 128)),
         "the longer side sets the scale");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(300, 900), 256), NSMakeSize(85, 256)),
         "tall pictures too");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(100, 80), 256), NSMakeSize(100, 80)),
         "a small picture is never enlarged");
    PASS(NSEqualSizes(SLThumbnailSize(NSMakeSize(5000, 2), 256), NSMakeSize(256, 1)),
         "never thinner than a pixel");
    PASS(NSEqualSizes(SLThumbnailSize(NSZeroSize, 256), NSZeroSize), "nothing for an empty picture");
  END_SET("thumbnail sizes")

  START_SET("covers to load")
    PASS(NSEqualRanges(SLCoverRange(50, 1000, 12), NSMakeRange(38, 25)), "around the front cover");
    PASS(NSEqualRanges(SLCoverRange(3, 1000, 12), NSMakeRange(0, 16)), "clipped at the start");
    PASS(NSEqualRanges(SLCoverRange(995, 1000, 12), NSMakeRange(983, 17)), "clipped at the end");
    PASS(NSEqualRanges(SLCoverRange(0, 5, 12), NSMakeRange(0, 5)), "all of a short list");
    PASS(NSEqualRanges(SLCoverRange(NSNotFound, 5, 12), NSMakeRange(0, 5)),
         "no selection counts as the last");
    PASS(SLCoverRange(0, 0, 12).length == 0, "nothing for an empty list");
  END_SET("covers to load")

  START_SET("the rows of the Album view")
    NSArray *groups = [NSArray arrayWithObjects: group(2, 5), group(7, 5), group(5, 5), group(0, 3), nil];
    SLAlbumRowLayout *l = [[[SLAlbumRowLayout alloc] initWithGroups: groups
      minimumRows: ^NSUInteger (id g) { return [g need]; }] autorelease];
    PASS([l.rows count] == 5 + 7 + 5 + 3, "short groups are padded to their picture");
    PASS([l.tracks count] == 14, "the songs alone");
    PASS([l.rows objectAtIndex: 1] == [[[groups objectAtIndex: 0] tracks] objectAtIndex: 1]
         && [l.rows objectAtIndex: 2] == [NSNull null], "songs first, then the padding");
    PASS(NSEqualRanges([l rowsOfGroup: 1], NSMakeRange(5, 7)), "a long group is not padded");
    PASS(NSEqualRanges([l rowsOfGroup: 3], NSMakeRange(17, 3)), "an empty group is all padding");
    PASS([l rowsOfGroup: 4].location == NSNotFound, "no rows past the last group");
    PASS([l groupOfRow: 0] == 0 && [l groupOfRow: 4] == 0, "padding belongs to its group");
    PASS([l groupOfRow: 5] == 1 && [l groupOfRow: 11] == 1 && [l groupOfRow: 12] == 2,
         "the group of every row");
    PASS([l groupOfRow: 19] == 3 && [l groupOfRow: 20] == NSNotFound, "and none past the end");
    PASS([l trackIndexOfRow: 1] == 1 && [l trackIndexOfRow: 5] == 2 && [l trackIndexOfRow: 12] == 9,
         "a row's place among the songs");
    PASS([l trackIndexOfRow: 2] == NSNotFound && [l trackIndexOfRow: 17] == NSNotFound
         && [l trackIndexOfRow: 20] == NSNotFound, "none for padding or past the end");
    SLAlbumRowLayout *plain = [[[SLAlbumRowLayout alloc] initWithGroups: groups minimumRows: nil]
      autorelease];
    PASS([plain.rows count] == 14, "no minimum, no padding");
    SLAlbumRowLayout *none = [[[SLAlbumRowLayout alloc] initWithGroups: [NSArray array]
      minimumRows: nil] autorelease];
    PASS([none.rows count] == 0 && [none groupOfRow: 0] == NSNotFound, "nothing for no groups");
  END_SET("the rows of the Album view")

  START_SET("10,000 songs")
    NSMutableArray *many = [NSMutableArray array];
    NSUInteger i;
    for (i = 0; i < 1000; i++) {
      [many addObject: group(10, 8)];
    }
    NSDate *start = [NSDate date];
    SLAlbumRowLayout *l = [[[SLAlbumRowLayout alloc] initWithGroups: many
      minimumRows: ^NSUInteger (id g) { return [g need]; }] autorelease];
    NSUInteger found = 0;
    for (i = 0; i < [l.rows count]; i++) {
      found += [l groupOfRow: i] == i / 10;
    }
    PASS(found == 10000, "every row finds its album");
    PASS([[NSDate date] timeIntervalSinceDate: start] < 0.5, "quickly");
  END_SET("10,000 songs")

  START_SET("the covers of albums, podcasts and stations")
    SLAlbum *named = [[SLAlbum new] autorelease];
    named.title = @"Coast";
    named.artist = @"Harbor";
    [named.tracks addObject: @"song"];
    SLAlbum *unnamed = [[SLAlbum new] autorelease];
    NSArray *items = SLCoverItemsOfAlbums([NSArray arrayWithObjects: named, unnamed, nil]);
    SLCoverItem *first = [items objectAtIndex: 0];
    PASS_EQUAL(first.title, @"Coast", "an album by its title");
    PASS_EQUAL(first.subtitle, @"Harbor", "and its artist");
    PASS(first.object == named && [first.tracks count] == 1 && first.badge == nil,
         "standing for the album, its songs beneath");
    PASS_EQUAL([[items objectAtIndex: 1] title], @"Unknown Album", "an album without a title");
    PASS_EQUAL([[items objectAtIndex: 1] subtitle], @"Unknown Artist", "nor an artist");

    Podcast *show = [Podcast podcastWithPropertyList:
      [NSDictionary dictionaryWithObjectsAndKeys: @"Field Notes", @"name", @"file:///a.xml", @"feedURL",
                                                  @"Aurora", @"artistName", nil]];
    Podcast *bare = [Podcast podcastWithPropertyList:
      [NSDictionary dictionaryWithObject: @"file:///b.xml" forKey: @"feedURL"]];
    items = SLCoverItemsOfPodcasts([NSArray arrayWithObjects: show, bare, nil],
                                   ^NSInteger (id p) { return p == show ? 3 : 0; });
    PASS_EQUAL([[items objectAtIndex: 0] title], @"Field Notes", "a podcast by its name");
    PASS_EQUAL([[items objectAtIndex: 0] badge], @"3", "badged with its unplayed episodes");
    PASS_EQUAL([[items objectAtIndex: 1] title], @"file:///b.xml", "without a name, by its feed");
    PASS([[items objectAtIndex: 1] badge] == nil, "nothing unplayed, no badge");
    PASS([[SLCoverItemsOfPodcasts([NSArray arrayWithObject: show], nil) objectAtIndex: 0] badge] == nil,
         "no counts, no badges");
    PASS(SLUnplayedBadge(-1) == nil && SLUnplayedBadge(0) == nil, "before the feed was read: none");

    RadioStation *station = [RadioStation stationWithPropertyList:
      [NSDictionary dictionaryWithObjectsAndKeys: @"Harbor FM", @"name", @"Jazz", @"subtext",
                                                  @"http://x/s", @"streamURL", nil]];
    items = SLCoverItemsOfStations([NSArray arrayWithObject: station]);
    PASS([[items objectAtIndex: 0] object] == station
         && [[[items objectAtIndex: 0] title] isEqual: @"Harbor FM"]
         && [[[items objectAtIndex: 0] subtitle] isEqual: @"Jazz"], "a station by its name");
    PASS(SLIndexOfCoverObject(items, station) == 0, "found by what it stands for");
    PASS(SLIndexOfCoverObject(items, show) == NSNotFound && SLIndexOfCoverObject(items, nil) == NSNotFound,
         "not found otherwise");
  END_SET("the covers of albums, podcasts and stations")

  START_SET("the songs below the grid")
    NSString *a1 = [NSString stringWithFormat: @"a%d", 1], *a2 = [NSString stringWithFormat: @"a%d", 2];
    NSString *b1 = [NSString stringWithFormat: @"b%d", 1], *c1 = [NSString stringWithFormat: @"c%d", 1];
    NSMutableArray *items = [NSMutableArray array];
    NSArray *groups = [NSArray arrayWithObjects: [NSArray arrayWithObjects: a1, a2, nil],
                                                 [NSArray arrayWithObject: b1],
                                                 [NSArray arrayWithObject: c1], nil];
    NSUInteger i;
    for (i = 0; i < [groups count]; i++) {
      SLCoverItem *item = [SLCoverItem itemWithTitle: @"t" subtitle: @"s" badge: nil object: nil];
      item.tracks = [groups objectAtIndex: i];
      [items addObject: item];
    }
    NSMutableIndexSet *chosen = [NSMutableIndexSet indexSetWithIndex: 2];
    [chosen addIndex: 0];
    NSArray *expected = [NSArray arrayWithObjects: a1, a2, c1, nil];
    PASS_EQUAL(SLTracksOfCoverItems(items, chosen), expected, "the chosen covers' songs, cover by cover");
    PASS([SLTracksOfCoverItems(items, [NSIndexSet indexSet]) count] == 0, "none chosen, no songs");
    PASS([SLTracksOfCoverItems(items, [NSIndexSet indexSetWithIndex: 7]) count] == 0, "past the end: none");

    PASS([SLIndexesOfCoverItemsWithTracks(items, [NSArray arrayWithObjects: a2, c1, nil])
          isEqualToIndexSet: chosen], "covers found again by any of their songs");
    PASS([SLIndexesOfCoverItemsWithTracks(items, [NSArray arrayWithObject: @"b1"]) count] == 0,
         "by the song itself, not an equal one");
    PASS([SLIndexesOfCoverItemsWithTracks(items, nil) count] == 0, "no songs, no covers");

    NSMutableArray *many = [NSMutableArray array];
    NSMutableArray *songs = [NSMutableArray array];
    for (i = 0; i < 10000; i++) {
      [songs addObject: [NSString stringWithFormat: @"song %lu", (unsigned long)i]];
      if (i % 10 == 9) {
        SLCoverItem *item = [SLCoverItem itemWithTitle: @"t" subtitle: @"s" badge: nil object: nil];
        item.tracks = [songs subarrayWithRange: NSMakeRange(i - 9, 10)];
        [many addObject: item];
      }
    }
    NSDate *start = [NSDate date];
    NSIndexSet *all = SLIndexesOfCoverItemsWithTracks(many, songs);
    PASS([all count] == 1000 && [SLTracksOfCoverItems(many, all) count] == 10000, "10,000 songs");
    PASS([[NSDate date] timeIntervalSinceDate: start] < 0.5, "quickly");
  END_SET("the songs below the grid")

  START_SET("covers above a list")
    PASS(SLCoverPaneHeight(600, 0.5, 160, 100) == 300, "the fraction remembered");
    PASS(SLCoverPaneHeight(600, 0.1, 160, 100) == 160, "covers keep their minimum");
    PASS(SLCoverPaneHeight(600, 0.95, 160, 100) == 500, "and so does the list");
    PASS(SLCoverPaneHeight(200, 0.5, 160, 100) == 100, "too small for both: shared");
    PASS(SLCoverPaneHeight(600, 0, 160, 100) == 270 && SLCoverPaneHeight(600, 3, 160, 100) == 270,
         "nonsense: the usual share");
    PASS(SLCoverPaneHeight(0, 0.5, 160, 100) == 0, "no room, no covers");
  END_SET("covers above a list")

  [arp release];
  return 0;
}
