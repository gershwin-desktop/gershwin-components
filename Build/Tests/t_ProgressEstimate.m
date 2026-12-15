/* t_ProgressEstimate.m - ObjectTesting coverage for the time a build has
   left, worded like the file manager's progress window.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BWProgressEstimate.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BWProgressEstimate *estimate;

  START_SET("a steady build")
    estimate = [[[BWProgressEstimate alloc] initWithTotal:100 startTime:0] autorelease];
    PASS([estimate secondsRemaining] < 0, "nothing is known before the first file")
    [estimate setDone:10 atTime:1];
    PASS([estimate secondsRemaining] < 0, "one second is too little to go on")
    [estimate setDone:20 atTime:2];
    [estimate setDone:30 atTime:3];
    PASS([estimate done] == 30, "the files done are kept")
    PASS(fabs([estimate secondsRemaining] - 7.0) < 0.01,
         "ten files a second leave seven seconds for seventy files")
  END_SET("a steady build")

  START_SET("counts never go back")
    estimate = [[[BWProgressEstimate alloc] initWithTotal:10 startTime:0] autorelease];
    [estimate setDone:6 atTime:1];
    [estimate setDone:4 atTime:2];
    PASS([estimate done] == 6, "a lower count is ignored")
    [estimate setDone:50 atTime:3];
    PASS([estimate done] == 10, "the count stops at the total")
  END_SET("counts never go back")

  START_SET("the total grows")
    estimate = [[[BWProgressEstimate alloc] initWithTotal:10 startTime:0] autorelease];
    [estimate setDone:10 atTime:1];
    [estimate setTotal:40];
    PASS([estimate total] == 40, "a library found later adds its files")
    [estimate setDone:20 atTime:2];
    PASS([estimate done] == 20, "files past the first total count")
    [estimate setTotal:-5];
    PASS([estimate total] == 0, "a total is never negative")
  END_SET("the total grows")

  START_SET("a smoothed rate")
    estimate = [[[BWProgressEstimate alloc] initWithTotal:1000 startTime:0] autorelease];
    [estimate setDone:10 atTime:1];
    [estimate setDone:20 atTime:2];
    [estimate setDone:120 atTime:3];
    PASS([estimate secondsRemaining] > 880.0 / 100.0,
         "one fast second does not set the rate on its own")
  END_SET("a smoothed rate")

  START_SET("wording of the time left")
    PASS([BWProgressEstimate descriptionOfSecondsRemaining:-1] == nil, "unknown says nothing")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:1], @"About 5 seconds",
               "a moment reads as five seconds")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:27], @"About 30 seconds",
               "seconds go in steps of five")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:70], @"About a minute",
               "a minute")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:600], @"About 10 minutes",
               "minutes")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:4000], @"About an hour",
               "an hour")
    PASS_EQUAL([BWProgressEstimate descriptionOfSecondsRemaining:3 * 3600], @"About 3 hours",
               "hours")
  END_SET("wording of the time left")

  START_SET("wording of the files")
    PASS_EQUAL([BWProgressEstimate descriptionOfFiles:12 ofTotal:340 secondsRemaining:-1],
               @"12 of 340 files", "the time is left out while unknown")
    PASS_EQUAL([BWProgressEstimate descriptionOfFiles:12 ofTotal:340 secondsRemaining:30],
               @"12 of 340 files - About 30 seconds", "files and the time left")
  END_SET("wording of the files")

  [pool release];
  return 0;
}
