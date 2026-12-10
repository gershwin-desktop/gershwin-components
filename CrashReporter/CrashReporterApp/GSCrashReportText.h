/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class GSCrashReport;

/* The words Crash Reporter shows for a report. Foundation only, so the
   wording can be tested without a display. */
@interface GSCrashReportText : NSObject

/* A date as people read it, e.g. "10 December 2026, 10:51:57" */
+ (NSString *)stringFromDate:(NSDate *)date;

/* The details window text: a readable summary of who crashed, when and
   how, with labels in one column, followed by the technical record
   (threads, registers, libraries, files) for developers. Meant for a
   monospaced font. */
+ (NSString *)detailsForReport:(GSCrashReport *)report;

@end
