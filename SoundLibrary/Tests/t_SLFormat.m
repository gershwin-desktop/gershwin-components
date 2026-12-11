/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLFormat.m - the numbers the window shows: counts, lengths, sizes and
 * the status line under the list.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLFormat.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("counts")
    PASS_EQUAL(SLFormatSongCount(1), @"1 song", "one song");
    PASS_EQUAL(SLFormatSongCount(0), @"0 songs", "no songs");
    PASS_EQUAL(SLFormatSongCount(1234), @"1,234 songs", "thousands are grouped");
    PASS_EQUAL(SLFormatInteger(1234567), @"1,234,567", "millions too");
    PASS_EQUAL(SLFormatInteger(999), @"999", "small numbers are not grouped");
  END_SET("counts")

  START_SET("times")
    PASS_EQUAL(SLFormatTime(0), @"0:00", "zero");
    PASS_EQUAL(SLFormatTime(65.9), @"1:05", "seconds are cut, not rounded");
    PASS_EQUAL(SLFormatTime(3723), @"1:02:03", "hours from an hour on");
    PASS_EQUAL(SLFormatTime(-3), @"0:00", "never negative");
    PASS_EQUAL(SLFormatTotalTime(49.5 * 60), @"49.5 minutes", "minutes below an hour");
    PASS_EQUAL(SLFormatTotalTime(60), @"1 minute", "one minute");
    PASS_EQUAL(SLFormatTotalTime(1.2 * 3600), @"1.2 hours", "hours below a day");
    PASS_EQUAL(SLFormatTotalTime(3.2 * 86400), @"3.2 days", "days");
    PASS_EQUAL(SLFormatTotalTime(2 * 86400), @"2 days", "a whole number has no decimal");
  END_SET("times")

  START_SET("sizes and the status line")
    PASS_EQUAL(SLFormatSize(500 * 1024), @"500 KB", "kilobytes");
    PASS_EQUAL(SLFormatSize((long long)(68.2 * 1024 * 1024)), @"68.2 MB", "megabytes");
    PASS_EQUAL(SLFormatSize((long long)(5.6 * 1024 * 1024 * 1024)), @"5.6 GB", "gigabytes");
    PASS_EQUAL(SLFormatStatusLine(1234, 3.2 * 86400, (long long)(5.6 * 1024 * 1024 * 1024)),
               @"1,234 songs, 3.2 days, 5.6 GB", "the status line");
    PASS_EQUAL(SLFormatStatusLine(0, 0, 0), @"", "nothing for an empty list");
  END_SET("sizes and the status line")

  START_SET("times typed in")
    PASS(SLParseTime(@"1:23") == 83, "minutes and seconds");
    PASS(SLParseTime(@"1:02:03") == 3723, "hours too");
    PASS(SLParseTime(@" 45 ") == 45, "seconds alone");
    PASS(SLParseTime(@"0:01.5") == 1.5, "fractions of a second");
    PASS(SLParseTime(@"") == -1 && SLParseTime(@"abc") == -1 && SLParseTime(@"1:75") == -1
         && SLParseTime(@"1::2") == -1 && SLParseTime(@"1.5:00") == -1, "nonsense is refused");
  END_SET("times typed in")

  [arp release];
  return 0;
}
