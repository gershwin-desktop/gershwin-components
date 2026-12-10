/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSCrashReport.h"
#import "GSCrashReportText.h"

static BOOL
contains(NSString *text, NSString *part)
{
  return [text rangeOfString:part].location != NSNotFound;
}

/* The value column of a "Label:  value" line */
static NSUInteger
valueColumn(NSString *text, NSString *label)
{
  NSRange line = [text lineRangeForRange:[text rangeOfString:label]];
  NSString *rest = [[text substringWithRange:line] substringFromIndex:[label length]];
  NSUInteger spaces = 0;
  while (spaces < [rest length] && [rest characterAtIndex:spaces] == ' ')
    spaces++;
  return [label length] + spaces;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
    {
      GSCrashReport *r = [[GSCrashReport alloc] init];
      r.applicationName = @"gs-crash-test";
      r.pid = 23717;
      r.executablePath = @"/System/Library/Tools/gs-crash-test";
      r.applicationVersion = @"";
      r.gnustepBaseVersion = @"unknown";
      r.faultAddress = @"Unknown";
      r.signal = @"SIGSEGV";
      r.classification = @"Invalid memory access";
      r.crashingThread = -1;
      r.coreAvailable = NO;
      r.coreUnavailableReason = @"no core dump was produced.";
      r.timestamp = [NSDate dateWithTimeIntervalSince1970:0];

      NSString *text = [GSCrashReportText detailsForReport:r];

      PASS([text hasPrefix:@"Process:"], "the report opens with the process");
      PASS(contains(text, @"gs-crash-test [23717]"),
           "the process is named with its process number");
      PASS(contains(text, @"Exception Type:     Invalid memory access (SIGSEGV)"),
           "the exception type reads in words with the signal after it");
      PASS(valueColumn(text, @"Process:") == valueColumn(text, @"Path:")
           && valueColumn(text, @"Path:") == valueColumn(text, @"Exception Type:"),
           "summary values start in one column");
      PASS(!contains(text, @"Version:"), "an empty version is left out");
      PASS(!contains(text, @"Base Library") && !contains(text, @"Fault Address"),
           "fields recorded as unknown are left out");
      PASS(!contains(text, @"Crashed Thread:  "),
           "an unknown crashed thread is left out of the summary");
      PASS(!contains(text, @"UNAVAILABLE") && !contains(text, @"UID")
           && !contains(text, @"Fault:"),
           "the summary has no developer abbreviations");
      PASS(contains(text, @"Report Detail:      Limited, the application's "
                          @"memory was not saved"),
           "a missing memory snapshot is explained in plain words");
      PASS(contains(text, @"Not saved (no core dump was produced.)"),
           "the technical reason stays in the files section");
      PASS(!contains(text, @"Crashed Thread State"),
           "a thread state with nothing recorded is left out");
      PASS(contains(text, @"No backtrace was recorded."),
           "an empty backtrace says so");
      PASS([text rangeOfString:@"Report Detail"].location
           < [text rangeOfString:@"Crashed Thread:\n"].location,
           "the backtrace follows the summary");

      r.crashingThread = 2;
      r.backtrace = @[ @"#0 main ()" ];
      text = [GSCrashReportText detailsForReport:r];
      PASS(contains(text, @"Thread 2 Crashed:\n    #0 main ()"),
           "the crashed thread heads its backtrace");
      [r release];
    }
  [arp release];
  return 0;
}
