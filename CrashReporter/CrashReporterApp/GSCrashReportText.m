/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSCrashReportText.h"
#import <GSCrashReport.h>
#import <GSCrashConstants.h>

/* Values start in one column, so labels are padded to this width */
static const NSUInteger GSCrashLabelWidth = 20;

/* The collectors write an empty string or "unknown" for a field they
   could not find out; either way there is nothing worth showing. */
static BOOL
gscr_has_text (NSString *value)
{
  return [value length] > 0
    && [value caseInsensitiveCompare:@"unknown"] != NSOrderedSame;
}

/* One "Label:   value" line, left out when the value is unknown */
static void
gscr_append_field (NSMutableString *s, NSString *label, NSString *value)
{
  if (!gscr_has_text (value))
    return;
  NSString *padded = [[label stringByAppendingString:@":"]
    stringByPaddingToLength:GSCrashLabelWidth withString:@" "
            startingAtIndex:0];
  [s appendFormat:@"%@%@\n", padded, value];
}

static void
gscr_append_lines (NSMutableString *s, NSArray<NSString *> *lines)
{
  for (NSString *line in lines)
    [s appendFormat:@"    %@\n", line];
}

/* An application bundle names itself; a bare tool has no identifier */
static NSString *
gscr_identifier (GSCrashReport *r)
{
  NSString *dir = [r.executablePath stringByDeletingLastPathComponent];
  if (![[dir pathExtension] isEqualToString:@"app"])
    return nil;
  return [[NSBundle bundleWithPath:dir] bundleIdentifier];
}

@implementation GSCrashReportText

+ (NSString *)stringFromDate:(NSDate *)date
{
  if (date == nil)
    return @"Unknown";
  NSDateFormatter *f = [[NSDateFormatter alloc] init];
  [f setDateFormat:@"d MMMM yyyy, HH:mm:ss"];
  return [f stringFromDate:date];
}

+ (NSString *)detailsForReport:(GSCrashReport *)r
{
  NSMutableString *s = [NSMutableString string];

  NSString *process = r.applicationName ?: @"Unknown";
  if (r.pid > 0)
    process = [NSString stringWithFormat:@"%@ [%d]", process, (int)r.pid];
  gscr_append_field (s, @"Process", process);
  gscr_append_field (s, @"Path", r.executablePath);
  gscr_append_field (s, @"Identifier", gscr_identifier (r));
  gscr_append_field (s, @"Version", r.applicationVersion);
  gscr_append_field (s, @"Date/Time", [self stringFromDate:r.timestamp]);
  NSMutableArray *os = [NSMutableArray array];
  for (NSString *part in @[ r.osName ?: @"", r.osVersion ?: @"" ])
    if (gscr_has_text (part))
      [os addObject:part];
  gscr_append_field (s, @"OS Version", [os componentsJoinedByString:@" "]);
  gscr_append_field (s, @"Architecture", r.architecture);
  [s appendString:@"\n"];

  NSString *type = r.classification;
  if (gscr_has_text (r.signal))
    type = gscr_has_text (type)
      ? [NSString stringWithFormat:@"%@ (%@)", type, r.signal] : r.signal;
  gscr_append_field (s, @"Exception Type", type);
  gscr_append_field (s, @"Exception", r.exceptionName);
  gscr_append_field (s, @"Exception Reason", r.exceptionReason);
  if (r.crashingThread >= 0)
    gscr_append_field (s, @"Crashed Thread",
                       [NSString stringWithFormat:@"%ld",
                                 (long)r.crashingThread]);
  if (gscr_has_text (r.diagnosis))
    gscr_append_field (s, @"Probable Cause",
                       gscr_has_text (r.diagnosisConfidence)
                         ? [NSString stringWithFormat:@"%@ (%@)",
                              r.diagnosis, r.diagnosisConfidence]
                         : r.diagnosis);
  if (!r.coreAvailable)
    gscr_append_field (s, @"Report Detail",
                       @"Limited, the application's memory was not saved");

  /* The technical record, for whoever fixes the crash */
  if (r.crashingThread >= 0)
    [s appendFormat:@"\nThread %ld Crashed:\n", (long)r.crashingThread];
  else
    [s appendString:@"\nCrashed Thread:\n"];
  if ([r.backtrace count] > 0)
    gscr_append_lines (s, r.backtrace);
  else
    [s appendString:@"    No backtrace was recorded.\n"];

  for (NSDictionary *t in r.threads)
    {
      if ([t[@"crashed"] boolValue])
        continue;
      if (gscr_has_text (t[@"name"]))
        [s appendFormat:@"\nThread %@ (%@):\n", t[@"id"], t[@"name"]];
      else
        [s appendFormat:@"\nThread %@:\n", t[@"id"]];
      gscr_append_lines (s, t[@"frames"]);
    }

  NSMutableString *state = [NSMutableString string];
  gscr_append_field (state, @"  Fault Address", r.faultAddress);
  gscr_append_field (state, @"  Instruction", r.instructionPointer);
  gscr_append_field (state, @"  Stack Pointer", r.stackPointer);
  gscr_append_field (state, @"  Signal Details", r.signalInfo);
  gscr_append_lines (state, r.registers);
  if ([state length] > 0)
    [s appendFormat:@"\nCrashed Thread State:\n%@", state];

  [s appendString:@"\nBinary Images:\n"];
  if ([r.loadedLibraries count] > 0)
    gscr_append_lines (s, r.loadedLibraries);
  else
    [s appendString:@"    None were recorded.\n"];

  [s appendString:@"\nEnvironment:\n"];
  gscr_append_field (s, @"  Host", r.hostname);
  gscr_append_field (s, @"  User ID",
                     [NSString stringWithFormat:@"%d", (int)r.uid]);
  gscr_append_field (s, @"  Base Library", r.gnustepBaseVersion);
  gscr_append_field (s, @"  GUI Library", r.gnustepGuiVersion);
  gscr_append_field (s, @"  Build ID", r.buildID);
  gscr_append_field (s, @"  Symbols",
                     r.symbolsAvailable ? @"Available" : @"Not available");

  [s appendString:@"\nFiles:\n"];
  gscr_append_field (s, @"  Folder", r.crashDirectory);
  if (r.coreAvailable)
    gscr_append_field (s, @"  Memory Snapshot", r.coreDumpPath);
  else
    gscr_append_field (s, @"  Memory Snapshot",
                       gscr_has_text (r.coreUnavailableReason)
                         ? [NSString stringWithFormat:@"Not saved (%@)",
                                     r.coreUnavailableReason]
                         : @"Not saved");
  return s;
}

@end
