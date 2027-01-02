/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimeZoneRules.h"
#import <math.h>

static NSString * const ZoneInfoDirectory = @"/usr/share/zoneinfo";
static NSString * const WallClockFile = @"/etc/wall_cmos_clock";

@implementation TZZone
@end

@implementation TimeZoneRules

/* Sign, degrees, two digits of minutes and optionally two of seconds. */
static BOOL ParseAngle(NSString *text, NSUInteger degreeDigits, double limit, double *angle)
{
  NSUInteger digits = [text length] - 1;
  if (digits != degreeDigits + 2 && digits != degreeDigits + 4)
    {
      return NO;
    }
  NSCharacterSet *others = [[NSCharacterSet characterSetWithCharactersInString:
    @"0123456789"] invertedSet];
  NSString *body = [text substringFromIndex: 1];
  if ([body rangeOfCharacterFromSet: others].location != NSNotFound)
    {
      return NO;
    }
  double value = [[body substringToIndex: degreeDigits] doubleValue];
  value += [[body substringWithRange: NSMakeRange(degreeDigits, 2)] doubleValue] / 60;
  if (digits == degreeDigits + 4)
    {
      value += [[body substringFromIndex: degreeDigits + 2] doubleValue] / 3600;
    }
  if (value > limit)
    {
      return NO;
    }
  *angle = [text characterAtIndex: 0] == '-' ? -value : value;
  return YES;
}

+ (BOOL)parseCoordinates:(NSString *)text latitude:(double *)latitude longitude:(double *)longitude
{
  NSCharacterSet *signs = [NSCharacterSet characterSetWithCharactersInString: @"+-"];
  if ([text length] < 2 || ![signs characterIsMember: [text characterAtIndex: 0]])
    {
      return NO;
    }
  NSRange second = [text rangeOfCharacterFromSet: signs
                                         options: 0
                                           range: NSMakeRange(1, [text length] - 1)];
  if (second.location == NSNotFound)
    {
      return NO;
    }
  return ParseAngle([text substringToIndex: second.location], 2, 90, latitude)
    && ParseAngle([text substringFromIndex: second.location], 3, 180, longitude);
}

+ (NSArray *)zonesFromTable:(NSString *)table
{
  NSMutableArray *zones = [NSMutableArray array];
  for (NSString *line in [table componentsSeparatedByString: @"\n"])
    {
      if ([line length] == 0 || [line hasPrefix: @"#"])
        {
          continue;
        }
      NSArray *fields = [line componentsSeparatedByString: @"\t"];
      double latitude = 0;
      double longitude = 0;
      if ([fields count] < 3
          || ![self parseCoordinates: [fields objectAtIndex: 1]
                            latitude: &latitude
                           longitude: &longitude])
        {
          return nil;
        }
      TZZone *zone = [[TZZone alloc] init];
      zone.countryCode = [fields objectAtIndex: 0];
      zone.name = [fields objectAtIndex: 2];
      zone.comment = [fields count] > 3 ? [fields objectAtIndex: 3] : @"";
      zone.latitude = latitude;
      zone.longitude = longitude;
      [zones addObject: zone];
    }
  return zones;
}

+ (TZZone *)zoneNamed:(NSString *)name inZones:(NSArray *)zones
{
  for (TZZone *zone in zones)
    {
      if ([zone.name isEqualToString: name])
        {
          return zone;
        }
    }
  return nil;
}

/* Distance as seen on the map, which joins at its left and right edges. */
+ (TZClockStorage)clockStorageForSystem:(NSString *)system
{
  if ([system isEqualToString: @"Linux"])
    {
      return TZClockStorageAdjtime;
    }
  if ([system isEqualToString: @"FreeBSD"])
    {
      return TZClockStorageWallFile;
    }
  return TZClockStorageNone;
}

+ (BOOL)adjtimeIsUTC:(NSString *)content
{
  NSArray *lines = [content componentsSeparatedByString: @"\n"];
  if ([lines count] < 3)
    {
      return NO;
    }
  NSString *third = [[lines objectAtIndex: 2] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [third caseInsensitiveCompare: @"UTC"] == NSOrderedSame;
}

+ (NSString *)adjtimeContentForUTC:(BOOL)utc
{
  return [NSString stringWithFormat: @"0.0 0 0\n0\n%@\n", utc ? @"UTC" : @"LOCAL"];
}

+ (NSArray *)sudoArgumentsForZone:(NSString *)zone
{
  return @[ @"-A", @"ln", @"-sfn",
            [ZoneInfoDirectory stringByAppendingPathComponent: zone], @"/etc/localtime" ];
}

+ (NSArray *)sudoArgumentsForUTC:(BOOL)utc storage:(TZClockStorage)storage
{
  switch (storage)
    {
      case TZClockStorageAdjtime:
        /* install sets the mode; a umask could otherwise hide a new file. */
        return @[ @"-A", @"install", @"-m", @"644", @"/dev/stdin", @"/etc/adjtime" ];
      case TZClockStorageWallFile:
        return utc ? @[ @"-A", @"rm", @"-f", WallClockFile ] : @[ @"-A", @"touch", WallClockFile ];
      case TZClockStorageNone:
        return nil;
    }
  return nil;
}

@end
