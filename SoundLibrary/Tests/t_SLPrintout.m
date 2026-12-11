/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLPrintout.m - the rows and totals of a printed song list.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLPrintout.h"
#import "SLTrack.h"

static SLTrack *song(NSString *name, NSString *artist, NSString *album, NSInteger ms, long long size)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = artist;
  t.album = album;
  t.totalTime = ms;
  t.size = size;
  return t;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("rows")
    NSArray *tracks = [NSArray arrayWithObjects:
      song(@"Meadow", @"The Pines", @"Spring", 185000, 1024 * 1024),
      song(nil, nil, nil, 0, 0), nil];
    NSArray *rows = SLPrintoutRows(tracks);
    NSArray *first = [NSArray arrayWithObjects:@"1", @"Meadow", @"3:05", @"The Pines", @"Spring", nil];
    NSArray *second = [NSArray arrayWithObjects:@"2", @"", @"", @"", @"", nil];
    PASS([rows count] == 2, "one row per song");
    PASS_EQUAL([rows objectAtIndex:0], first, "number, name, time, artist, album");
    PASS_EQUAL([rows objectAtIndex:1], second, "missing values print as nothing");
    PASS([SLPrintoutColumnTitles() count] == [first count], "a title for every column");
    PASS([SLPrintoutRows([NSArray array]) count] == 0, "no rows for no songs");
  END_SET("rows")

  START_SET("long values")
    PASS_EQUAL(SLPrintoutFit(@"Short", 10), @"Short", "short text stays");
    PASS_EQUAL(SLPrintoutFit(@"0123456789", 10), @"0123456789", "text of the limit stays");
    PASS_EQUAL(SLPrintoutFit(@"0123456789A", 10), @"012345678\u2026", "longer text is cut");
    PASS_EQUAL(SLPrintoutFit(@"Long Way Home", 6), @"Long\u2026", "no space before the ellipsis");
    PASS_EQUAL(SLPrintoutFit(@"Cafe\u0301 Society", 6), @"Cafe\u0301\u2026",
               "an accent stays with its letter");
    PASS_EQUAL(SLPrintoutFit(@"Cafe\u0301 Society", 5), @"Caf\u2026",
               "a letter whose accent does not fit is left out with it");
    PASS_EQUAL(SLPrintoutFit(@"Caf\u00e9 Society", 5), @"Caf\u00e9\u2026", "a precomposed letter too");
    PASS_EQUAL(SLPrintoutFit(nil, 5), @"", "nothing for no text");
    NSString *longName = [@"" stringByPaddingToLength:100 withString:@"x" startingAtIndex:0];
    NSArray *row = [SLPrintoutRows([NSArray arrayWithObject:song(longName, longName, longName, 1000, 1)])
                    objectAtIndex:0];
    PASS([[row objectAtIndex:1] length] <= 40 && [[row objectAtIndex:3] length] <= 26
         && [[row objectAtIndex:4] length] <= 26, "every column is kept to its width");
  END_SET("long values")

  START_SET("totals")
    NSArray *tracks = [NSArray arrayWithObjects:
      song(@"A", nil, nil, 30 * 60000, 40 * 1024 * 1024),
      song(@"B", nil, nil, 19 * 60000 + 30000, (long long)(28.2 * 1024 * 1024)), nil];
    PASS_EQUAL(SLPrintoutTotals(tracks), @"2 songs, 49.5 minutes, 68.2 MB", "count, time and size");
    PASS_EQUAL(SLPrintoutTotals([NSArray array]), @"", "nothing for no songs");
  END_SET("totals")

  [arp release];
  return 0;
}
