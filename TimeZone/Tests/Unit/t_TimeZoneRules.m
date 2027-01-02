/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimeZoneRules.h"
#import "Testing.h"
#import <math.h>

static BOOL Near(double a, double b)
{
  return fabs(a - b) < 0.001;
}

int main(void)
{
  @autoreleasepool {
    double lat = 0;
    double lon = 0;

    START_SET("coordinates")
    PASS([TimeZoneRules parseCoordinates: @"+4011+04430" latitude: &lat longitude: &lon]
         && Near(lat, 40 + 11.0 / 60) && Near(lon, 44.5), "degrees and minutes")
    PASS([TimeZoneRules parseCoordinates: @"-720041+0023206" latitude: &lat longitude: &lon]
         && Near(lat, -(72 + 41.0 / 3600)) && Near(lon, 2 + 32.0 / 60 + 6.0 / 3600), "with seconds")
    PASS(![TimeZoneRules parseCoordinates: @"" latitude: &lat longitude: &lon], "empty")
    PASS(![TimeZoneRules parseCoordinates: @"+4011" latitude: &lat longitude: &lon], "no longitude")
    PASS(![TimeZoneRules parseCoordinates: @"+40a1+04430" latitude: &lat longitude: &lon], "not digits")
    PASS(![TimeZoneRules parseCoordinates: @"+9911+04430" latitude: &lat longitude: &lon], "out of range")
    END_SET("coordinates")

    START_SET("the zone table")
    NSString *table = @"# comment\nDE\t+5230+01322\tEurope/Berlin\tmost of Germany\n"
                      @"FJ\t-1808+17825\tPacific/Fiji\nWS\t-1350-17144\tPacific/Apia\n";
    NSArray *zones = [TimeZoneRules zonesFromTable: table];
    PASS([zones count] == 3, "one per line")
    TZZone *berlin = [TimeZoneRules zoneNamed: @"Europe/Berlin" inZones: zones];
    PASS_EQUAL(berlin.countryCode, @"DE", "country")
    PASS_EQUAL(berlin.comment, @"most of Germany", "comment")
    PASS_EQUAL([[zones objectAtIndex: 1] comment], @"", "no comment")
    PASS([TimeZoneRules zoneNamed: @"Europe/Berlin; rm" inZones: zones] == nil, "only table names")
    PASS([TimeZoneRules zonesFromTable: @"DE\tEurope/Berlin\n"] == nil, "a broken line fails")
    END_SET("the zone table")

    START_SET("the hardware clock")
    PASS([TimeZoneRules clockStorageForSystem: @"Linux"] == TZClockStorageAdjtime, "Linux")
    PASS([TimeZoneRules clockStorageForSystem: @"FreeBSD"] == TZClockStorageWallFile, "FreeBSD")
    PASS([TimeZoneRules clockStorageForSystem: @"OpenBSD"] == TZClockStorageNone, "OpenBSD")
    PASS([TimeZoneRules clockStorageForSystem: @"NextBSD"] == TZClockStorageNone, "NextBSD")
    PASS([TimeZoneRules adjtimeIsUTC: @"0.0 0 0\n0\nutc\n"], "third line")
    PASS(![TimeZoneRules adjtimeIsUTC: @"0.0 0 0\n0\nLOCAL\n"], "local")
    PASS(![TimeZoneRules adjtimeIsUTC: @"0.0 0 0\n"], "no third line")
    PASS_EQUAL([TimeZoneRules adjtimeContentForUTC: YES], @"0.0 0 0\n0\nUTC\n", "written UTC")
    PASS_EQUAL([TimeZoneRules adjtimeContentForUTC: NO], @"0.0 0 0\n0\nLOCAL\n", "written local")
    END_SET("the hardware clock")

    START_SET("privileged commands")
    PASS_EQUAL([TimeZoneRules sudoArgumentsForZone: @"Europe/Berlin"],
               (@[ @"-A", @"ln", @"-sfn", @"/usr/share/zoneinfo/Europe/Berlin", @"/etc/localtime" ]),
               "the zone link")
    PASS_EQUAL([TimeZoneRules sudoArgumentsForUTC: YES storage: TZClockStorageAdjtime],
               (@[ @"-A", @"install", @"-m", @"644", @"/dev/stdin", @"/etc/adjtime" ]),
               "adjtime is fed through a pipe, no temporary file")
    PASS_EQUAL([TimeZoneRules sudoArgumentsForUTC: YES storage: TZClockStorageWallFile],
               (@[ @"-A", @"rm", @"-f", @"/etc/wall_cmos_clock" ]), "UTC has no marker")
    PASS_EQUAL([TimeZoneRules sudoArgumentsForUTC: NO storage: TZClockStorageWallFile],
               (@[ @"-A", @"touch", @"/etc/wall_cmos_clock" ]), "local time has one")
    PASS([TimeZoneRules sudoArgumentsForUTC: YES storage: TZClockStorageNone] == nil, "unsupported")
    END_SET("privileged commands")
  }
  return 0;
}
