/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailDates.m - the dates of the message list and the message header
 * as the user's locale writes them (run with LANG=en_US.UTF-8, as the
 * checks expect US English).  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailUtil.h"

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *c = [[[NSDateComponents alloc] init] autorelease];
	[c setYear: 2025];
	[c setMonth: 12];
	[c setDay: 4];
	[c setHour: 23];
	[c setMinute: 28];
	NSDate *d = [cal dateFromComponents: c];
	NSString *s;

	s = MailListDate(d);
	PASS_EQUAL(s, @"12/4/25", "an older message has the short date, month first: %s", [s UTF8String]);
	s = MailLongDate(d);
	PASS([s hasPrefix: @"Thursday, December 4, 2025 at "], "the header has the full date: %s", [s UTF8String]);
	PASS([s rangeOfString: @"11:28"].location != NSNotFound && [s hasSuffix: @"PM"], "and the time with AM or PM: %s", [s UTF8String]);
	s = MailListDate([NSDate dateWithTimeIntervalSinceNow: -60]);
	PASS([s hasSuffix: @"M"], "a message of today has its time: %s", [s UTF8String]);
	PASS_EQUAL(MailListDate(nil), @"", "no date is empty");

	/* the Date Received column: the day and always the time */
	s = MailColumnDate(d);
	PASS([s hasPrefix: @"12/4/25 "] && [s rangeOfString: @"11:28"].location != NSNotFound,
	    "an older message has its date and time: %s", [s UTF8String]);
	s = MailColumnDate([NSDate dateWithTimeIntervalSinceNow: -60]);
	PASS([s hasPrefix: @"Today "] && [s hasSuffix: @"M"], "a message of today says Today and its time: %s", [s UTF8String]);
	s = MailColumnDate([NSDate dateWithTimeIntervalSinceNow: -86400]);
	PASS([s hasPrefix: @"Yesterday "], "a message of yesterday says Yesterday: %s", [s UTF8String]);
	PASS_EQUAL(MailColumnDate(nil), @"", "no date is empty in the column too");

	[pool release];
	return 0;
}
