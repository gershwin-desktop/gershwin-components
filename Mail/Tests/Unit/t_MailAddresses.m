/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailAddresses.m - addresses as lists store and show them, and Window >
 * Previous Recipients: the people written to,
 * read from the address lines of sent messages. Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailUtil.h"

static NSArray *
row(NSString *list, NSTimeInterval t)
{
	return [NSArray arrayWithObjects: list, [NSDate dateWithTimeIntervalSince1970: t], nil];
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	NSArray *rows = [NSArray arrayWithObjects:
	    row(@"Bob Miller <bob@example.org>, carol@example.net", 100),
	    row(@"\"Jones, Carol\" <Carol@Example.net>", 300),
	    row(@"Bob <BOB@example.org>", 50),
	    row(@"", 400),
	    row(@"Dave Brown <dave@example.com>", 200), nil];
	NSArray *r = MailRecipientsWrittenTo(rows, nil);
	PASS([r count] == 3, "one entry per address, whatever its case");
	PASS_EQUAL([[r objectAtIndex: 0] objectForKey: @"Address"], @"Carol@Example.net", "the newest first");
	PASS_EQUAL([[r objectAtIndex: 0] objectForKey: @"Name"], @"Jones, Carol", "the name last used, without quotes");
	PASS_EQUAL([[r objectAtIndex: 0] objectForKey: @"Date"], [NSDate dateWithTimeIntervalSince1970: 300],
	    "the date last written to");
	PASS_EQUAL([[r objectAtIndex: 1] objectForKey: @"Address"], @"dave@example.com", "then the others by date");
	PASS_EQUAL([[r objectAtIndex: 2] objectForKey: @"Name"], @"Bob Miller", "a name from the newest message");
	PASS_EQUAL([[r objectAtIndex: 2] objectForKey: @"Date"], [NSDate dateWithTimeIntervalSince1970: 100],
	    "an older message does not make the date older");

	r = MailRecipientsWrittenTo([NSArray arrayWithObject: row(@"carol@example.net", 10)], nil);
	PASS_EQUAL([[r objectAtIndex: 0] objectForKey: @"Name"], @"", "a bare address has no name");

	r = MailRecipientsWrittenTo(rows, [NSSet setWithObject: @"carol@example.net"]);
	PASS([r count] == 2 && ![[[r objectAtIndex: 0] objectForKey: @"Address"] isEqual: @"Carol@Example.net"],
	    "an address removed from the list stays out, whatever its case");

	PASS_EQUAL(MailFormatAddress(@"Bob Miller", @"bob@example.org"), @"Bob Miller <bob@example.org>", "a plain name");
	PASS_EQUAL(MailFormatAddress(@"Jones, Carol", @"carol@example.net"), @"\"Jones, Carol\" <carol@example.net>",
	    "a name with a comma is quoted");
	PASS_EQUAL(MailFormatAddress(@"Ann \"Nan\" Lee", @"ann@example.org"), @"\"Ann \\\"Nan\\\" Lee\" <ann@example.org>",
	    "quotes in a quoted name are escaped");
	PASS_EQUAL(MailFormatAddress(@"", @"dave@example.com"), @"dave@example.com", "no name, the bare address");
	PASS_EQUAL(MailAddressPart(MailFormatAddress(@"Jones, Carol", @"carol@example.net")), @"carol@example.net",
	    "and the address is read back");
	PASS([MailSplitAddresses([NSString stringWithFormat: @"%@, %@", MailFormatAddress(@"Jones, Carol", @"carol@example.net"),
	    MailFormatAddress(@"Bob", @"bob@example.org")]) count] == 2, "a list of them splits into the people");

	PASS_EQUAL(MailDisplayNames(@"\"Jones, Carol\" <carol@example.net>, dave@example.com, Bob Miller <bob@example.org>"),
	    @"Jones, Carol, dave@example.com, Bob Miller", "a list shows the names, else the addresses");
	PASS_EQUAL(MailDisplayNames(MailFormatAddress(@"Ann \"Nan\" Lee", @"ann@example.org")), @"Ann \"Nan\" Lee",
	    "without the escapes of a quoted name");

	PASS([MailRecipientsWrittenTo(nil, nil) count] == 0, "no sent mail, nobody");

	[pool release];
	return 0;
}
