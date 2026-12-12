/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailMbox.m - File > Import Mailboxes: an mbox file split into its
 * messages, as they then go to the server. Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailUtil.h"

static NSData *
d(const char *s)
{
	return [NSData dataWithBytes: s length: strlen(s)];
}

static NSString *
str(NSData *data)
{
	return [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	NSArray *m = MailMboxMessages(d("From a@b Sat Dec 12 01:02:03 2026\nSubject: one\n\nHello\n\n"
	    "From c@d Sat Dec 12 01:02:04 2026\nSubject: two\n\nBye\n"));
	PASS([m count] == 2, "two messages");
	PASS_EQUAL(str([m objectAtIndex: 0]), @"Subject: one\r\n\r\nHello\r\n", "the first, without its From line and "
	    "the empty line after it, in CRLF");
	PASS_EQUAL(str([m objectAtIndex: 1]), @"Subject: two\r\n\r\nBye\r\n", "the second");

	m = MailMboxMessages(d("From a@b x\nSubject: q\n\n>From the start\n>>From deeper\nFrom inside a line\n"));
	PASS([m count] == 1, "a From line not after an empty line starts no message");
	PASS_EQUAL(str([m lastObject]), @"Subject: q\r\n\r\nFrom the start\r\n>From deeper\r\nFrom inside a line\r\n",
	    "quoted From lines lose one >");

	m = MailMboxMessages(d("From a@b x\r\nSubject: crlf\r\n\r\nBody\r\n\r\n"));
	PASS_EQUAL(str([m lastObject]), @"Subject: crlf\r\n\r\nBody\r\n", "CRLF files read the same");

	m = MailMboxMessages(d("Subject: eml\n\n>From stays\n"));
	PASS([m count] == 1 && [str([m lastObject]) isEqualToString: @"Subject: eml\r\n\r\n>From stays\r\n"],
	    "a file that is no mbox is one message, as it is");

	PASS([MailMboxMessages(d("")) count] == 0, "an empty file has none");
	PASS([MailMboxMessages(d("From a@b x\n\n")) count] == 0, "nor an mbox of empty messages");

	[pool release];
	return 0;
}
