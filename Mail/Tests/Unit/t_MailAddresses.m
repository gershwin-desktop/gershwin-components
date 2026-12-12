/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailAddresses.m - addresses as lists store and show them. Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailUtil.h"

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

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

	[pool release];
	return 0;
}
