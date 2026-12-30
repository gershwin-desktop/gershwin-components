/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RewindSchedule.h"
#import "Testing.h"

static NSString *MakeDir(NSString *root, NSString *name)
{
  NSString *path = [root stringByAppendingPathComponent:name];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return path;
}

static void WriteText(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *ReadText(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *home = MakeDir(root, @"home");
    NSString *library = [home stringByAppendingPathComponent:@"Library/Rewind"];
    NSString *file = [library stringByAppendingPathComponent:@"Schedule"];
    NSString *error = nil;

    START_SET("the schedule file")
    RewindSchedule *fresh = [[RewindSchedule alloc] initWithHome:home];
    PASS(!fresh.enabled && [fresh.frequency isEqual:@"hourly"] && [fresh.time isEqual:@"02:00"] &&
             fresh.keepDays == 14 && fresh.thin && fresh.beforeUpdate && fresh.removeWhenLow,
         "without a file it is what the job does by itself")
    PASS([fresh writeWithError:&error] && [files fileExistsAtPath:file],
         "the folder is made when it is missing")
    WriteText(file, @"# mine\nenabled = 1 \nfreq=daily\nat=07:30 sharp\nkeep=030\nthin=0\nlow=no\n"
                    @"\nextra=kept\nfreq=weekly\n");
    RewindSchedule *read = [[RewindSchedule alloc] initWithHome:home];
    PASS(read.enabled && [read.frequency isEqual:@"weekly"] && [read.time isEqual:@"07:30"],
         "keys are trimmed, the last line counts, a value ends at a blank")
    PASS(read.keepDays == 14 && !read.thin && read.removeWhenLow && read.beforeUpdate,
         "a leading zero is refused, a flag is off only for 0")
    PASS(read.usesTime && !fresh.usesTime, "weekly snapshots have a time, hourly ones do not")
    read.time = @"7.30";
    PASS(![read writeWithError:&error] && [error length] > 0 &&
             [ReadText(file) hasPrefix:@"# mine"],
         "a time that is none is refused and nothing is written")
    read.time = @"23:59";
    read.keepDays = 90;
    PASS([read writeWithError:&error], "a good schedule is written")
    PASS_EQUAL(ReadText(file),
               @"enabled=1\nfreq=weekly\nat=23:59\nkeep=90\nthin=0\nbefore=1\nlow=1\n# mine\n"
               @"extra=kept\n",
               "the keys of the job first, then the lines that were there")
    PASS([RewindSchedule isTime:@"00:00"] && ![RewindSchedule isTime:@"24:00"] &&
             ![RewindSchedule isTime:@"12:60"] && ![RewindSchedule isTime:nil],
         "a time is from 00:00 to 23:59")
    END_SET("the schedule file")

    START_SET("the job")
    RewindSchedule *schedule = [[RewindSchedule alloc] initWithHome:home];
    NSString *now = [library stringByAppendingPathComponent:@"SnapshotNow"];
    PASS([schedule requestSnapshotNowWithError:&error] && [files fileExistsAtPath:now] &&
             [[NSData dataWithContentsOfFile:now] length] == 0,
         "Snapshot Now leaves an empty file for the job")
    PASS([schedule status] == nil && [[RewindSchedule textForStatus:nil] isEqual:@""],
         "no report, no text")
    WriteText([library stringByAppendingPathComponent:@"Status"],
              @"count = 3\nlatest= rewind-20261201-123456 \nused=1572864\n");
    NSString *text = [RewindSchedule textForStatus:[schedule status]];
    PASS([text hasPrefix:@"3 snapshots, the latest from "] && [text hasSuffix:@", using 1.5 MB."],
         "the report as a sentence: %s", [text UTF8String])
    PASS_EQUAL(([RewindSchedule
                   textForStatus:@{ @"count" : @"1", @"latest" : @"rewind-20261301-123456",
                                    @"used" : @"0" }]),
               @"1 snapshot, using 0.0 MB.", "one snapshot, and a date that does not exist")

    NSString *job = [root stringByAppendingPathComponent:@"job"];
    WriteText(job, @"#!/bin/sh\n");
    MakeDir(home, @".zfs/snapshot");
    PASS(![RewindSchedule isAvailableForHome:home jobPath:job], "the job must be executable")
    [files setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:job error:NULL];
    PASS([RewindSchedule isAvailableForHome:home jobPath:job], "then the pane can be used")
    PASS(![RewindSchedule isAvailableForHome:library jobPath:job],
         "but not for a home without snapshots of its own")
    END_SET("the job")

    START_SET("the texts")
    NSDictionary *english =
        [NSDictionary dictionaryWithContentsOfFile:@"../../English.lproj/Localizable.strings"];
    PASS([english count] > 0, "there are texts")
    for (NSString *language in @[ @"German", @"Japanese" ]) {
      NSDictionary *other = [NSDictionary
          dictionaryWithContentsOfFile:[NSString stringWithFormat:@"../../%@.lproj/Localizable.strings",
                                                                  language]];
      PASS_EQUAL([NSSet setWithArray:[other allKeys]], [NSSet setWithArray:[english allKeys]],
                 "all of them in %s", [language UTF8String])
    }
    NSString *sources = [ReadText(@"../../RewindPane.m")
        stringByAppendingString:ReadText(@"../../RewindSchedule.m")];
    for (NSString *key in english) {
      NSString *literal = [NSString stringWithFormat:@"@\"%@\"", key];
      PASS([sources rangeOfString:literal].location != NSNotFound,
           "\"%s\" is used", [key UTF8String])
    }
    END_SET("the texts")
    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
