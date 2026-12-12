/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailSort.m - the orders of the message list's columns: subjects
 * without their Re:, the marks on top, ties newest first.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailSort.h"
#import "MailMessage.h"

static MailMessageInfo *
message(NSString *from, NSString *subject, int flags, BOOL attachment, NSTimeInterval age)
{
	MailMessageInfo *m = [[[MailMessageInfo alloc] init] autorelease];
	m->fromName = [from retain];
	m->subject = [subject retain];
	m->flags = flags;
	m->attachment = attachment;
	m->date = [[NSDate dateWithTimeIntervalSinceReferenceDate: 800000000 - age] retain];
	return m;
}

static NSString *
senders(NSArray *msgs)
{
	return [[msgs valueForKey: @"fromName"] componentsJoinedByString: @","];
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	PASS_EQUAL(MailSubjectForSorting(@"Re: Fwd: RE: Plans"), @"plans", "Re: and Fwd: in front do not count");
	PASS_EQUAL(MailSubjectForSorting(@"  Lunch"), @"lunch", "nor spaces in front");
	PASS_EQUAL(MailSubjectForSorting(@"Return of the books"), @"return of the books", "a word starting with re stays");
	PASS_EQUAL(MailSubjectForSorting(nil), @"", "no subject sorts first");

	NSArray *all = [NSArray arrayWithObjects:
	    message(@"carol", @"Re: Budget", MailFlagSeen, NO, 10),
	    message(@"alice", @"Zoo trip", 0, YES, 30),
	    message(@"Bob", @"Budget", MailFlagSeen | MailFlagFlagged, NO, 20),
	    message(@"dave", @"agenda", 0, NO, 40), nil];

	PASS_EQUAL(senders(MailSortedMessages(all, MailSortDate, NO)), @"carol,Bob,alice,dave", "newest first");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortDate, YES)), @"dave,alice,Bob,carol", "oldest first");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortFrom, YES)), @"alice,Bob,carol,dave", "senders in any case");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortSubject, YES)), @"dave,carol,Bob,alice",
	    "subjects without Re:, a reply before what it answers when newer");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortStatus, YES)), @"alice,dave,carol,Bob", "unread on top, newest first");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortFlag, YES)), @"Bob,carol,alice,dave", "flagged on top");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortAttachment, YES)), @"alice,carol,Bob,dave", "attachments on top");
	PASS_EQUAL(senders(MailSortedMessages(all, nil, NO)), @"carol,Bob,alice,dave", "no key sorts by date");

	/* the columns View > Columns adds */
	((MailMessageInfo *)[all objectAtIndex: 1])->priority = MailPriorityLow;
	((MailMessageInfo *)[all objectAtIndex: 3])->priority = MailPriorityHigh;
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortPriority, YES)), @"dave,carol,Bob,alice",
	    "high priority on top, low at the bottom, the rest newest first");
	((MailMessageInfo *)[all objectAtIndex: 1])->priority = 0;
	((MailMessageInfo *)[all objectAtIndex: 3])->priority = 0;
	((MailMessageInfo *)[all objectAtIndex: 0])->to = [@"zed <z@example.org>" retain];
	((MailMessageInfo *)[all objectAtIndex: 1])->to = [@"Mia <m@example.org>" retain];
	((MailMessageInfo *)[all objectAtIndex: 3])->to = [@"anna <a@example.org>, Mia <m@example.org>" retain];
	((MailMessageInfo *)[all objectAtIndex: 0])->size = 2048;
	((MailMessageInfo *)[all objectAtIndex: 1])->size = 900000;
	((MailMessageInfo *)[all objectAtIndex: 2])->size = 512;
	((MailMessageInfo *)[all objectAtIndex: 3])->size = 2048;
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortTo, YES)), @"Bob,dave,alice,carol",
	    "recipients in any case, none first");
	((MailMessageInfo *)[all objectAtIndex: 1])->to = [@"\"Mia, Ms\" <m@example.org>" retain];
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortTo, YES)), @"Bob,dave,alice,carol",
	    "by the names shown, not a name's quotes");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortSize, NO)), @"alice,carol,dave,Bob",
	    "largest first, equal ones newest first");
	PASS_EQUAL(senders(MailSortedMessages(all, MailSortSize, YES)), @"Bob,carol,dave,alice", "smallest first");

	[pool release];
	return 0;
}
