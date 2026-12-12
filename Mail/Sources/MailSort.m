/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailSort: the orders of the message list's columns (see MailSort.h). */
#import "MailSort.h"
#import "MailUtil.h"

NSString *const MailSortStatus = @"status";
NSString *const MailSortFlag = @"flag";
NSString *const MailSortAttachment = @"attachment";
NSString *const MailSortFrom = @"from";
NSString *const MailSortSubject = @"subject";
NSString *const MailSortDate = @"date";
NSString *const MailSortTo = @"to";
NSString *const MailSortMailbox = @"mailbox";
NSString *const MailSortSize = @"size";
NSString *const MailSortPriority = @"priority";

NSString *
MailSubjectForSorting(NSString *subject)
{
	static NSArray *prefixes;
	NSString *s = [subject stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	BOOL again = YES;
	if (prefixes == nil) {
		prefixes = [[NSArray alloc] initWithObjects: @"re:", @"fwd:", @"fw:", @"aw:", @"wg:", @"sv:", nil];
	}
	if (s == nil) {
		return @"";
	}
	/* "Re: Fwd: Re: Plans" sorts as "Plans" */
	while (again) {
		NSEnumerator *e = [prefixes objectEnumerator];
		NSString *p;
		again = NO;
		while ((p = [e nextObject]) != nil) {
			if ([[s lowercaseString] hasPrefix: p]) {
				s = [[s substringFromIndex: [p length]]
				    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
				again = YES;
			}
		}
	}
	return [s lowercaseString];
}

static NSComparisonResult
compare_bools(BOOL a, BOOL b)
{
	/* YES sorts first, as a column of marks shows the marked rows on top */
	if (a == b) {
		return NSOrderedSame;
	}
	return a ? NSOrderedAscending : NSOrderedDescending;
}

NSArray *
MailSortedMessages(NSArray *msgs, NSString *key, BOOL ascending)
{
	if (key == nil) {
		key = MailSortDate;
	}
	return [msgs sortedArrayWithOptions: NSSortStable usingComparator: ^NSComparisonResult(id x, id y) {
		MailMessageInfo *a = x, *b = y;
		NSComparisonResult r = NSOrderedSame;
		if ([key isEqualToString: MailSortStatus]) {
			r = compare_bools([a isUnread], [b isUnread]);
		} else if ([key isEqualToString: MailSortFlag]) {
			r = compare_bools(([a flags] & MailFlagFlagged) != 0, ([b flags] & MailFlagFlagged) != 0);
		} else if ([key isEqualToString: MailSortAttachment]) {
			r = compare_bools([a hasAttachment], [b hasAttachment]);
		} else if ([key isEqualToString: MailSortFrom]) {
			r = [[a sender] caseInsensitiveCompare: [b sender]];
		} else if ([key isEqualToString: MailSortSubject]) {
			r = [MailSubjectForSorting([a subject]) compare: MailSubjectForSorting([b subject])];
		} else if ([key isEqualToString: MailSortTo]) {
			/* by what the column shows: the names, not a name's quotes */
			r = [MailDisplayNames([a to]) caseInsensitiveCompare: MailDisplayNames([b to])];
		} else if ([key isEqualToString: MailSortMailbox]) {
			NSString *x = [[[MailStore sharedStore] mailboxWithID: [a mbid]] displayName];
			NSString *y = [[[MailStore sharedStore] mailboxWithID: [b mbid]] displayName];
			r = [(x ? x : @"") caseInsensitiveCompare: (y ? y : @"")];
		} else if ([key isEqualToString: MailSortPriority]) {
			/* as the marks: the rows that have one on top, high above low */
			r = [a priority] > [b priority] ? NSOrderedAscending : [a priority] < [b priority] ? NSOrderedDescending : NSOrderedSame;
		} else if ([key isEqualToString: MailSortSize]) {
			r = [a size] < [b size] ? NSOrderedAscending : [a size] > [b size] ? NSOrderedDescending : NSOrderedSame;
		} else {
			r = [[a date] compare: [b date]];
		}
		if (!ascending) {
			r = -r;
		}
		if (r == NSOrderedSame && ![key isEqualToString: MailSortDate]) {
			r = [[b date] compare: [a date]];
		}
		return r;
	}];
}
