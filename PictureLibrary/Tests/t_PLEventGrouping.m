/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLEventGrouping.m - an import's photos grouped into events by the
 * day, the week or a gap in time, or all together; the names events get
 * from their dates; and events kept apart per import.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLEventGrouping.h"
#import "PLLibrary.h"
#import "PLPhoto.h"
#import "PLFormat.h"

static NSDate *at(int y, int m, int d, int h, int min)
{
  NSDateComponents *c = [[NSDateComponents new] autorelease];
  [c setYear: y]; [c setMonth: m]; [c setDay: d]; [c setHour: h]; [c setMinute: min];
  NSCalendar *cal = [[[NSCalendar alloc] initWithCalendarIdentifier: NSGregorianCalendar] autorelease];
  [cal setTimeZone: [NSTimeZone defaultTimeZone]];
  return [cal dateFromComponents: c];
}

static PLPhoto *taken(NSString *name, NSDate *date)
{
  PLPhoto *p = [[PLPhoto new] autorelease];
  p.originalName = name;
  p.path = name;
  p.dateTaken = date;
  return p;
}

static NSArray *names(NSArray *groups)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSArray *g in groups)
    {
      [out addObject: [[g valueForKey: @"originalName"] componentsJoinedByString: @","]];
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneWithName: @"America/New_York"]];

  /* A trip: two photos late on Friday, one early Saturday, two on
     Monday of the next week, one without a date */
  NSArray *trip = @[
    taken(@"e", at(2024, 6, 10, 9, 0)),
    taken(@"a", at(2024, 6, 7, 21, 0)),
    taken(@"c", at(2024, 6, 8, 1, 30)),
    taken(@"b", at(2024, 6, 7, 23, 15)),
    taken(@"x", nil),
    taken(@"f", at(2024, 6, 10, 18, 0)),
  ];

  START_SET("splits")
    PASS_EQUAL(names(PLGroupPhotosIntoEvents(trip, PLEventSplitDay)),
               (@[@"a,b", @"c", @"e,f", @"x"]), "by day, local time; undated ones last, together");
    PASS_EQUAL(names(PLGroupPhotosIntoEvents(trip, PLEventSplitWeek)),
               (@[@"a,b,c", @"e,f", @"x"]), "by week, Monday to Sunday");
    PASS_EQUAL(names(PLGroupPhotosIntoEvents(trip, PLEventSplitGap)),
               (@[@"a,b,c", @"e", @"f", @"x"]), "by gaps of more than eight hours");
    PASS_EQUAL(names(PLGroupPhotosIntoEvents(trip, PLEventSplitImport)),
               (@[@"a,b,c,e,f,x"]), "or all in one");
    PASS([PLGroupPhotosIntoEvents(@[], PLEventSplitDay) count] == 0, "nothing makes no events");
  END_SET("splits")

  START_SET("week")
    NSArray *weekend = @[taken(@"sun", at(2024, 6, 9, 12, 0)), taken(@"mon", at(2024, 6, 10, 8, 0))];
    PASS([PLGroupPhotosIntoEvents(weekend, PLEventSplitWeek) count] == 2, "Sunday and Monday are two weeks");
    PASS(PLDayNumber(at(2001, 1, 1, 0, 30)) == 0 && PLDayNumber(at(2001, 1, 1, 23, 30)) == 0,
         "days are counted in local time");
    PASS(PLDayNumber(at(2000, 12, 31, 12, 0)) == -1, "also before 2001");
  END_SET("week")

  START_SET("names")
    PASS_EQUAL(PLEventNameForPhotos(@[taken(@"a", at(2024, 6, 7, 9, 0))]), @"Jun 7, 2024", "one day");
    PASS_EQUAL(PLEventNameForPhotos(@[taken(@"a", at(2024, 6, 7, 9, 0)), taken(@"b", at(2024, 6, 9, 9, 0))]),
               @"Jun 7 - 9, 2024", "days of a month");
    PASS_EQUAL(PLEventNameForPhotos(@[taken(@"a", at(2024, 6, 30, 9, 0)), taken(@"b", at(2024, 7, 2, 9, 0))]),
               @"Jun 30 - Jul 2, 2024", "across months");
    PASS_EQUAL(PLEventNameForPhotos(@[taken(@"a", at(2023, 12, 30, 9, 0)), taken(@"b", at(2024, 1, 2, 9, 0))]),
               @"Dec 30, 2023 - Jan 2, 2024", "across years");
    PLPhoto *undated = taken(@"x", nil);
    undated.dateImported = at(2024, 3, 5, 10, 0);
    PASS_EQUAL(PLEventNameForPhotos(@[undated]), @"Imported Mar 5, 2024", "undated ones by their import");
  END_SET("names")

  START_SET("imports")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    NSArray *first = [lib importPhotos: @[taken(@"a", at(2024, 6, 7, 9, 0)), taken(@"b", at(2024, 6, 8, 9, 0))]
                                  date: at(2024, 6, 9, 0, 0) split: PLEventSplitDay];
    NSArray *second = [lib importPhotos: @[taken(@"c", at(2024, 6, 7, 10, 0))]
                                   date: at(2024, 6, 10, 0, 0) split: PLEventSplitDay];
    PASS([first count] == 2 && [second count] == 1, "each import makes its own events");
    PASS([[lib events] count] == 3, "even for a day an earlier import had");
    PASS_EQUAL([[lib lastImportPhotos] valueForKey: @"originalName"], @[@"c"], "the last import is known");
    PASS_EQUAL([[lib events] valueForKey: @"name"], (@[@"Jun 7, 2024", @"Jun 7, 2024", @"Jun 8, 2024"]),
               "events are in the order they were taken");
    PLEvent *e = first[0];
    PASS_EQUAL([[lib photosInEvent: e] valueForKey: @"originalName"], @[@"a"], "with their photos");
    [lib mergeEvents: @[e, second[0]]];
    PASS([[lib events] count] == 2 && [[lib photosInEvent: e] count] == 2, "events can be merged");
    [lib moveToTrash: [lib photosInEvent: [lib events][1]]];
    PASS([[lib events] count] == 1, "an event whose photos are all in the Trash is not shown");
  END_SET("imports")

  [arp release];
  return 0;
}
