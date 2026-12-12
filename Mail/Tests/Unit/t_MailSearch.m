/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailSearch.m - the search field's words narrowed to one field by the
 * scope bar (From, To, Subject), as MailParseSearch then reads them, and
 * the conditions of a smart mailbox as the search they make and back.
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

	PASS_EQUAL(MailCountOf(1, @"message"), @"1 message", "one message");
	PASS_EQUAL(MailCountOf(0, @"message"), @"0 messages", "no messages");
	PASS_EQUAL(MailCountOf(3, @"mailbox"), @"3 mailboxes", "mailboxes");

	/* smart mailboxes: the editor's conditions as a search, and back */
#define COND(f, v) [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: (f)], @"Field", (v), @"Value", nil]
	NSArray *conds = [NSArray arrayWithObjects: COND(MailSmartFrom, @"Carol Jones"), COND(MailSmartSubject, @"report"),
	    COND(MailSmartUnread, @""), COND(MailSmartAttachment, @""), COND(MailSmartAfter, @"2026-12-01"),
	    COND(MailSmartText, @"figures"), nil];
	PASS_EQUAL(MailSmartQuery(conds), @"from:\"Carol Jones\" subject:report is:unread has:attachment after:2026-12-01 figures",
	    "the conditions as the search they make");
	PASS_EQUAL(MailSmartQuery([NSArray arrayWithObjects: COND(MailSmartTo, @"  "), COND(MailSmartFlagged, @"x"), nil]),
	    @"is:flagged", "an empty text is left out, a mark needs none");
	PASS_EQUAL(MailSmartQuery([NSArray arrayWithObject: COND(MailSmartSubject, @"the \"plan\"")]), @"subject:\"the plan\"",
	    "quotes inside a value are dropped");
	NSArray *back = MailSmartConditions(MailSmartQuery(conds));
	PASS([back count] == [conds count], "the search reads back into as many conditions");
	PASS_EQUAL([NSSet setWithArray: back], [NSSet setWithArray: conds], "and the same ones");
	PASS_EQUAL(MailSmartQuery(MailSmartConditions(@"from:ivy lunch is:read before:2026-11-30")),
	    @"from:ivy lunch is:read before:2026-11-30", "a search typed by hand opens in the editor as it is");
	PASS([MailSmartConditions(@"") count] == 0, "an empty search has no conditions");
	PASS(MailSmartFieldTakesValue(MailSmartBefore) && !MailSmartFieldTakesValue(MailSmartRead),
	    "dates take a value, marks do not");

	/* the Downloads folder of Preferences > General */
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSString *tmp = NSTemporaryDirectory();
	[ud setObject: tmp forKey: @"MailDownloadsFolder"];
	PASS_EQUAL(MailDownloadsFolder(), tmp, "the folder chosen is where attachments go");
	[ud setObject: @"/no/such/folder" forKey: @"MailDownloadsFolder"];
	NSString *fallback = MailDownloadsFolder();
	PASS([fallback isEqualToString: [NSHomeDirectory() stringByAppendingPathComponent: @"Downloads"]] ||
	    [fallback isEqualToString: NSHomeDirectory()], "a folder that went leaves Downloads, or the home folder");
	[ud removeObjectForKey: @"MailDownloadsFolder"];

	[pool release];
	return 0;
}
