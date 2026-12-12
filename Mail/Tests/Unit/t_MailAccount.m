/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailAccount.m - setting up Gmail: which addresses are Gmail, the
 * servers filled in for them, the app password as Google shows it, and
 * what the panel says when Google refuses a password, and the mailboxes
 * chosen in Mailbox > Use This Mailbox For.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailAccount.h"
#import "MailUtil.h"

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	PASS([MailAccount isGmail: @"jane@gmail.com"], "gmail.com is Gmail");
	PASS([MailAccount isGmail: @"Jane@GoogleMail.com"], "googlemail.com is Gmail, in any case");
	PASS(![MailAccount isGmail: @"jane@example.org"], "another domain is not Gmail");
	PASS(![MailAccount isGmail: @"gmail.com"], "a bare domain is no address");

	MailAccount *a = [MailAccount accountForEmail: @"jane@gmail.com"];
	PASS_EQUAL([a imapHost], @"imap.gmail.com", "a Gmail address gets Gmail's IMAP server");
	PASS_EQUAL([a smtpHost], @"smtp.gmail.com", "and Gmail's SMTP server");

	PASS_EQUAL([MailAccount password: @"abcd efgh ijkl mnop" forEmail: @"jane@gmail.com"], @"abcdefghijklmnop",
	    "an app password copied with Google's spaces works");
	PASS_EQUAL([MailAccount password: @" abcd efgh ijkl mnop\n" forEmail: @"jane@gmail.com"], @"abcdefghijklmnop",
	    "and with a line break picked up when copying");
	PASS_EQUAL([MailAccount password: @"my pass word" forEmail: @"jane@example.org"], @"my pass word",
	    "other accounts keep spaces in their passwords");

	PASS([MailAccount gmailAdviceForError: @"[ALERT] Application-specific password required: https://support.google.com/accounts/answer/185833 (Failure)"] != nil,
	    "Google asking for an app password gets advice");
	PASS([MailAccount gmailAdviceForError: @"[AUTHENTICATIONFAILED] Invalid credentials (Failure)"] != nil,
	    "a refused password gets advice");
	PASS([MailAccount gmailAdviceForError: @"Cannot connect to imap.gmail.com:993: Network is unreachable"] == nil,
	    "a network error is shown as it is");
	PASS([MailAccount gmailAdviceForError: nil] == nil, "no error, no advice");

	PASS([[MailAccount gmailAppPasswordURL] hasPrefix: @"https://myaccount.google.com/"],
	    "Create App Password opens the Google account's page");

	/* Use This Mailbox For: the user's choice over the server's mark */
#define BOX(n, s) [NSDictionary dictionaryWithObjectsAndKeys: (n), @"Name", @"/", @"Delimiter", (s), @"Special", nil]
	NSArray *listed = [NSArray arrayWithObjects: BOX(@"INBOX", @"inbox"), BOX(@"Sent", @"sent"),
	    BOX(@"Sent Messages", nil), BOX(@"Spam", nil), BOX(@"Junk", @"junk"), nil];
	PASS(MailApplyMailboxUses(listed, nil) == listed, "no choices: the list as the server gave it");
	NSArray *used = MailApplyMailboxUses(listed, [NSDictionary dictionaryWithObjectsAndKeys: @"Sent Messages", @"sent",
	    @"Spam", @"junk", @"INBOX", @"trash", nil]);
	PASS_EQUAL([used valueForKey: @"Special"], ([NSArray arrayWithObjects: @"inbox", [NSNull null], @"sent", @"junk",
	    [NSNull null], nil]), "the chosen mailboxes take the uses, the server's own lose them, the Inbox stays");
	PASS_EQUAL([used valueForKey: @"Name"], [listed valueForKey: @"Name"], "every mailbox is still there, in order");

	[pool release];
	return 0;
}
