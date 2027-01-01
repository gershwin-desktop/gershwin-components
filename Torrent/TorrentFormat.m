/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentFormat.h"

#include <math.h>

@implementation TorrentFormat

/* Transmission shows whole numbers without decimals, small values with two and
 * larger ones with one, and moves to the next unit at 999.95. */
static NSString *ValueString(double value, NSArray<NSString *> *units)
{
  NSUInteger index = 0;

  for (;;)
    {
      BOOL last = index + 1 >= units.count;

      if (fabs(value - floor(value)) < 0.001 && (value < 999.5 || last))
        {
          return [NSString stringWithFormat: @"%.0f %@", value, units[index]];
        }
      if (value < 99.995)
        {
          return [NSString stringWithFormat: @"%.2f %@", value, units[index]];
        }
      if (value < 999.95 || last)
        {
          return [NSString stringWithFormat: @"%.1f %@", value, units[index]];
        }
      value /= 1000.0;
      index++;
    }
}

+ (NSString *)storageString: (unsigned long long)bytes
{
  if (bytes == 0)
    {
      return @"None";
    }
  return ValueString((double)bytes, @[@"B", @"kB", @"MB", @"GB", @"TB"]);
}

+ (NSString *)speedString: (double)kiloBytesPerSecond
{
  return ValueString(kiloBytesPerSecond, @[@"kB/s", @"MB/s", @"GB/s"]);
}

+ (NSString *)downloadSpeedString: (double)kiloBytesPerSecond
{
  return [@"\u25BC " stringByAppendingString: [self speedString: kiloBytesPerSecond]];
}

+ (NSString *)uploadSpeedString: (double)kiloBytesPerSecond
{
  return [@"\u25B2 " stringByAppendingString: [self speedString: kiloBytesPerSecond]];
}

/* Truncates instead of rounding, so that 99.999% is never shown as done. */
static double Truncated(double value, int decimals)
{
  double factor = pow(10, decimals);
  return floor(value * factor + 1e-9) / factor;
}

+ (NSString *)percentString: (double)percent
{
  if (percent < 5.0)
    {
      return [NSString stringWithFormat: @"%.2f", Truncated(percent, 2)];
    }
  if (percent < 100.0)
    {
      return [NSString stringWithFormat: @"%.1f", Truncated(percent, 1)];
    }
  return [NSString stringWithFormat: @"%.0f", percent];
}

+ (NSString *)ratioString: (double)ratio
{
  if ((int)ratio == -1)
    {
      return @"None";
    }
  if ((int)ratio == -2)
    {
      return @"\u221E";
    }
  return [self percentString: ratio];
}

static NSString *Counted(long long count, NSString *unit)
{
  return [NSString stringWithFormat: @"%lld %@%@", count, unit, count == 1 ? @"" : @"s"];
}

+ (NSString *)timeString: (NSTimeInterval)seconds
{
  long long total = seconds > 0 ? (long long)seconds : 0;

  if (total < 60)
    {
      return Counted(total, @"second");
    }
  if (total < 3600)
    {
      return Counted(total / 60, @"minute");
    }
  if (total < 86400)
    {
      return Counted(total / 3600, @"hour");
    }
  return Counted(total / 86400, @"day");
}

+ (NSString *)timeOfDayString: (NSInteger)minutes
{
  return [NSString stringWithFormat: @"%02ld:%02ld", (long)(minutes / 60), (long)(minutes % 60)];
}

+ (NSInteger)minutesFromTimeOfDay: (NSString *)text
{
  NSScanner *scanner = [NSScanner scannerWithString: text];
  [scanner setCharactersToBeSkipped: nil];
  int hour = 0;
  int minute = 0;

  if (![scanner scanInt: &hour] || ![scanner scanString: @":" intoString: NULL]
      || ![scanner scanInt: &minute] || ![scanner isAtEnd]
      || hour < 0 || hour > 23 || minute < 0 || minute > 59)
    {
      return -1;
    }
  return hour * 60 + minute;
}

+ (NSString *)dateString: (NSTimeInterval)secondsSince1970
{
  if (secondsSince1970 <= 0)
    {
      return @"Never";
    }
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setDateFormat: @"yyyy-MM-dd HH:mm"];
  return [formatter stringFromDate: [NSDate dateWithTimeIntervalSince1970: secondsSince1970]];
}

@end
