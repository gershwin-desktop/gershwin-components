/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLCovers.m - what the grid and Album Flow show.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLCovers.h"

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

  [arp release];
  return 0;
}
