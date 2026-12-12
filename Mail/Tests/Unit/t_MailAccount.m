/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <unistd.h>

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

	PASS_EQUAL([MailAccount password: @"abcd efgh ijkl mnop" forEmail: @"jane@gmail.com" imapHost: nil], @"abcdefghijklmnop",
	    "an app password copied with Google's spaces works");
	PASS_EQUAL([MailAccount password: @" abcd efgh ijkl mnop\n" forEmail: @"jane@gmail.com" imapHost: nil], @"abcdefghijklmnop",
	    "and with a line break picked up when copying");
	PASS_EQUAL([MailAccount password: @"my pass word" forEmail: @"jane@example.org" imapHost: nil], @"my pass word",
	    "other accounts keep spaces in their passwords");

	PASS([MailAccount gmailAdviceForError: @"[ALERT] Application-specific password required: https://support.google.com/accounts/answer/185833 (Failure)"] != nil,
	    "Google asking for an app password gets advice");
	PASS([MailAccount gmailAdviceForError: @"[AUTHENTICATIONFAILED] Invalid credentials (Failure)"] != nil,
	    "a refused password gets advice");
	PASS_EQUAL([MailAccount password: @"abcd\u00A0efgh\u200Bijkl mnop" forEmail: @"jane@gmail.com" imapHost: nil], @"abcdefghijklmnop",
	    "no-break and zero-width spaces copied from the browser go too");
	PASS_EQUAL([MailAccount password: @"abcd efgh ijkl mnop" forEmail: @"jane@example.org" imapHost: @"imap.gmail.com"],
	    @"abcdefghijklmnop", "a domain of one's own whose mail Google keeps gets the same treatment");
	PASS([MailAccount isGoogleHosted: @"jane@example.org" imapHost: @" IMAP.Gmail.com "], "Google's server marks such a domain");
	PASS(![MailAccount isGoogleHosted: @"jane@example.org" imapHost: @"imap.example.org"], "another server does not");
	PASS([MailAccount gmailAppPasswordProblem: @"abcdefghijklmnop"] == nil, "16 letters can be an app password");
	PASS([MailAccount gmailAppPasswordProblem: @"ABCDefghijklmnop"] == nil, "in either case");
	PASS([[MailAccount gmailAppPasswordProblem: @"abcdefghijklmno"] rangeOfString: @"this one has 15"].location != NSNotFound,
	    "15 letters are refused, saying how many there are");
	PASS([MailAccount gmailAppPasswordProblem: @"abcdefghijklmnopq"] != nil, "17 letters are refused");
	PASS([MailAccount gmailAppPasswordProblem: @"MyGoogle-Pass123"] != nil,
	    "a Google password with digits or signs is refused before Google sees it");
	PASS([MailAccount gmailAppPasswordProblem: @""] != nil, "an empty one is refused");
	PASS([[MailAccount gmailAdviceForError: @"Login failed: [AUTHENTICATIONFAILED] Invalid credentials (Failure)"]
	    rangeOfString: @"Google answered: [AUTHENTICATIONFAILED] Invalid credentials (Failure)"].location != NSNotFound,
	    "the advice keeps Google's own answer");
	PASS([[MailAccount gmailAdviceForError: @"Login failed: [ALERT] Please log in via your web browser: https://support.google.com/mail/accounts/answer/78754 (Failure)"]
	    rangeOfString: @"in the browser"].location != NSNotFound,
	    "Google asking for a sign-in in the browser says so");
	PASS([MailAccount gmailAdviceForError: @"Login failed: [ALERT] Too many simultaneous connections. (Failure)"] == nil,
	    "another refusal is shown as Google words it");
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

	/* Mailbox > Subscriptions */
	NSDictionary *(^box)(NSString *, NSString *) = ^NSDictionary *(NSString *n, NSString *sp) {
		return [NSDictionary dictionaryWithObjectsAndKeys: n, @"Name", @"/", @"Delimiter", sp, @"Special", nil];
	};
	NSArray *server = [NSArray arrayWithObjects: box(@"INBOX", @"inbox"), box(@"Sent", @"sent"), box(@"Lists", nil),
	    box(@"Lists/gnustep", nil), box(@"Lists/other", nil), box(@"Old", nil), box(@"Work", nil), nil];
	NSSet *subs = [NSSet setWithObjects: @"INBOX", @"Lists/gnustep", @"Work", nil];
	PASS(MailSubscribedMailboxes(server, nil) == server, "without subscriptions every mailbox is shown");
	PASS_EQUAL([MailSubscribedMailboxes(server, subs) valueForKey: @"Name"], ([NSArray arrayWithObjects: @"INBOX", @"Sent",
	    @"Lists", @"Lists/gnustep", @"Work", nil]), "the subscribed, their parents and the special mailboxes are shown");
	NSString *acct = [NSString stringWithFormat: @"t-subscriptions-%d", (int)getpid()];
	PASS(MailShowsSubscribedOnly(acct, subs), "subscriptions besides the Inbox: only those are shown at first");
	PASS(!MailShowsSubscribedOnly(acct, [NSSet setWithObject: @"INBOX"]), "the Inbox alone: everything is shown");
	PASS(!MailShowsSubscribedOnly(acct, nil), "and so without subscriptions");
	MailSetShowsSubscribedOnly(acct, NO);
	PASS(!MailShowsSubscribedOnly(acct, subs), "the user's choice wins");
	MailSetShowsSubscribedOnly(acct, YES);
	PASS(MailShowsSubscribedOnly(acct, nil), "either way");
	NSMutableDictionary *only = [[[[NSUserDefaults standardUserDefaults] dictionaryForKey: @"MailSubscribedOnly"]
	    mutableCopy] autorelease];
	[only removeObjectForKey: acct];
	[[NSUserDefaults standardUserDefaults] setObject: only forKey: @"MailSubscribedOnly"];
	PASS_EQUAL(MailMailboxEntryTitle(box(@"Lists/gnustep", nil)), @"    gnustep", "a mailbox's line: its leaf, indented");
	PASS_EQUAL(MailMailboxEntryTitle(box(@"Entw&APw-rfe", nil)), @"Entw\u00fcrfe", "its name decoded");
	NSArray *shuffled = [NSArray arrayWithObjects: box(@"Lists B", nil), box(@"Lists/z", nil), box(@"lists", nil),
	    box(@"Lists/a", nil), nil];
	PASS_EQUAL([[shuffled sortedArrayUsingFunction: (NSInteger (*)(id, id, void *))MailCompareMailboxEntries context: NULL]
	    valueForKey: @"Name"], ([NSArray arrayWithObjects: @"lists", @"Lists/a", @"Lists/z", @"Lists B", nil]),
	    "each mailbox comes under its parent");

	[pool release];
	return 0;
}
