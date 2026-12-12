/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailSearch.m - the search field's words narrowed to one field by the
 * scope bar (From, To, Subject), as MailParseSearch then reads them.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailUtil.h"

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	PASS_EQUAL(MailScopedSearch(@"bob", nil), @"bob", "the entire message: the words as typed");
	PASS_EQUAL(MailScopedSearch(@"bob miller", @"from"), @"from:bob from:miller", "each word in the field");
	PASS_EQUAL(MailScopedSearch(@"\"bob miller\" lunch", @"subject"), @"subject:\"bob miller\" subject:lunch",
	    "a quoted phrase stays one");
	PASS_EQUAL(MailScopedSearch(@"lunch is:unread after:2026-01-01", @"to"), @"to:lunch is:unread after:2026-01-01",
	    "filters typed by hand stay as they are");
	PASS_EQUAL(MailScopedSearch(@"  bob  ", @"from"), @"from:bob", "spaces around do not count");

	NSDictionary *q = MailParseSearch(MailScopedSearch(@"\"bob miller\" ivy", @"from"));
	PASS_EQUAL([q objectForKey: @"From"], ([NSArray arrayWithObjects: @"bob miller", @"ivy", nil]),
	    "the search reads them as senders");
	PASS([[q objectForKey: @"Words"] count] == 0, "with no free words left");

	[pool release];
	return 0;
}
