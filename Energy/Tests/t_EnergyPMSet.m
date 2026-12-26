/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* What the panes make of pmset(1) and ioreg(8) output on a system where
 * powerd owns power management (NextBSD).  The fixtures are in the exact
 * format NextBSD's pmset prints (nextbsd-userland
 * src/PowerManagement/pmset/pmset.m), including the lines that are easy to
 * misread: "AC attached; not charging" has a semicolon of its own, "(no
 * estimate)" stands where the time would be, and a machine with no battery
 * prints nothing but the power source.  Headless; nothing here runs pmset. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "EnergyPMSet.h"

static NSDictionary *Batt(NSString *output)
{
    return [EnergyPMSet batteryInfoFromOutput:output];
}

/* "source percent status minutes" in one string, so a failure shows the
   whole reading at once. */
static NSString *Summary(NSDictionary *info)
{
    return [NSString stringWithFormat:@"%@ %d \"%@\" %d",
        [info objectForKey:@"source"],
        [[info objectForKey:@"percent"] intValue],
        [info objectForKey:@"status"],
        [[info objectForKey:@"minutesRemaining"] intValue]];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("pmset -g batt")
        /* A Raspberry Pi or any desktop: powerd reports AC and lists no
           battery at all. */
        PASS_EQUAL(Summary(Batt(@"Now drawing from 'AC Power'\n")),
                   @"AC -1 \"\" -1",
                   "no battery: AC, no level, no status");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'Battery Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t84%; discharging; 3:12 remaining present: true\n")),
                   @"Battery 84 \"Discharging\" 192",
                   "discharging with an estimate");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'AC Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t41%; charging; (no estimate) present: true\n")),
                   @"AC 41 \"Charging\" -1",
                   "charging while powerd has no estimate yet");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'AC Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t100%; AC attached; not charging present: true\n")),
                   @"AC 100 \"Not Charging\" -1",
                   "AC attached but not charging is one status, not two");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'AC Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t100%; charged; 0:00 remaining present: true\n")),
                   @"AC 100 \"Charged\" 0",
                   "charged");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'AC Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t97%; finishing charge; 0:07 remaining present: true\n")),
                   @"AC 97 \"Finishing Charge\" 7",
                   "finishing charge");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'Battery Power'\n"
                                @" -InternalBattery-0 (id=4653155)\t9%; discharging; 0:21 remaining (Poor/High) present: true\n"
                                @"\tBattery Warning: Early\n")),
                   @"Battery 9 \"Discharging\" 21",
                   "health suffix and warning line do not leak into the reading");

        PASS_EQUAL(Summary(Batt(@"Now drawing from 'UPS Power'\n"
                                @" -Back-UPS ES 700 (id=1234)\t70%; discharging; 0:15 remaining present: true\n")),
                   @"UPS 70 \"Discharging\" 15",
                   "a UPS is reported as one, not as a battery");

        PASS_EQUAL(Summary(Batt(@"")),
                   @"Unknown -1 \"\" -1",
                   "no output (powerd not running) is unknown, never AC");
    END_SET("pmset -g batt")

    START_SET("pmset -g")
        /* As printed on the Pi 500: a setting name may contain spaces. */
        NSDictionary *s = [EnergyPMSet settingsFromOutput:
            @"Currently in use:\n"
            @" sleep                1\n"
            @" disksleep            10\n"
            @" Sleep On Power Button 1\n"
            @" ttyskeepawake        1\n"
            @" displaysleep         10\n"];
        PASS_EQUAL([s objectForKey:@"displaysleep"], @"10", "displaysleep");
        PASS_EQUAL([s objectForKey:@"sleep"], @"1", "sleep");
        PASS_EQUAL([s objectForKey:@"Sleep On Power Button"], @"1",
                   "names with spaces keep them");

        /* pmset notes overrides after the value; the number is what is set. */
        s = [EnergyPMSet settingsFromOutput:
            @"Currently in use:\n"
            @" sleep                10 (sleep prevented by caffeinate)\n"
            @" displaysleep         0\n"];
        PASS_EQUAL([s objectForKey:@"sleep"], @"10", "override note is dropped");
        PASS_EQUAL([s objectForKey:@"displaysleep"], @"0", "0 is never, kept");
    END_SET("pmset -g")

    START_SET("pmset -g cap")
        /* As printed on the Pi 500, which offers neither womp nor
           autorestart. */
        NSSet *caps = [EnergyPMSet capabilitiesFromOutput:
            @"Capabilities for AC Power:\n"
            @" displaysleep\n"
            @" disksleep\n"
            @" sleep\n"
            @" ttyskeepawake\n"];
        PASS([caps count] == 4, "the heading is not a capability");
        PASS([caps containsObject:@"disksleep"], "disksleep is supported");
        PASS(![caps containsObject:@"womp"], "womp is not");
        PASS([[EnergyPMSet capabilitiesFromOutput:@""] count] == 0,
             "no output supports nothing");
    END_SET("pmset -g cap")

    START_SET("IOSleepSupported")
        PASS(![EnergyPMSet sleepSupportedFromIORegOutput:
                 @"+-o IOPMrootDomain  <class IOPMrootDomain>\n"
                 @"  | \"DisablePowerButtonSleep\" = No\n"
                 @"  | \"IOPMSystemSleepType\" = 2\n"
                 @"  | \"IOSleepSupported\" = No\n"
                 @"  | \"System Capabilities\" = 15\n"],
             "an arm64 root domain cannot sleep");
        PASS([EnergyPMSet sleepSupportedFromIORegOutput:
                 @"+-o IOPMrootDomain  <class IOPMrootDomain>\n"
                 @"  | \"IOSleepSupported\" = Yes\n"],
             "an S3 machine can");
        PASS(![EnergyPMSet sleepSupportedFromIORegOutput:@""],
             "no root domain is no sleep, not a guess");
    END_SET("IOSleepSupported")

    [pool release];
    return 0;
}
