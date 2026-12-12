/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailRules.m - a rule that gives new mail a color, and the colors the
 * index keeps for messages by their Message-ID.  Headless; run with
 * MAILAPP_SUPPORT_DIR set to an empty directory. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailRules.h"

static MailMessageInfo *
message(NSString *from, NSString *messageId)
{
	MailMessageInfo *m = [[[MailMessageInfo alloc] init] autorelease];
	m->fromName = [from retain];
	m->fromAddr = [@"news@example.org" retain];
	m->subject = [@"This week" retain];
	m->messageId = [messageId retain];
	return m;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat: @"t_MailRules-%d", getpid()]];
	[[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
	setenv("MAILAPP_SUPPORT_DIR", [dir fileSystemRepresentation], 1);

	PASS_EQUAL([MailMessageColorNames() objectAtIndex: 4], @"Blue", "the fifth color is blue");

	MailRule *r = [[[MailRule alloc] init] autorelease];
	r->text = [@"Newsletter" retain];
	r->field = MailRuleFrom;
	r->action = MailRuleColor;
	r->color = 6;
	MailRule *back = [MailRule ruleWithPlist: [r plist]];
	PASS(back->action == MailRuleColor && back->color == 6, "the color survives saving the rule");
	PASS_EQUAL([back summary], @"From contains “Newsletter” → Color Purple", "the list names the color");
	PASS(![back endsRun], "a color leaves the rules after it to run");
	PASS([back matches: message(@"Newsletter", @"<a@example.org>") account: @"x"], "the rule finds its mail");

	MailRule *c = [[[MailRule alloc] init] autorelease];
	c->text = [@"invoice" retain];
	c->field = MailRuleSubject;
	c->action = MailRuleCopy;
	c->mailbox = [@"Receipts" retain];
	MailRule *cb = [MailRule ruleWithPlist: [c plist]];
	PASS(cb->action == MailRuleCopy && [cb->mailbox isEqualToString: @"Receipts"], "a copy keeps its mailbox when saved");
	PASS_EQUAL([cb summary], @"Subject contains “invoice” → Copy to Receipts", "the list says where the copy goes");
	PASS(![cb endsRun], "a copy leaves the message where it is, for the rules after it");

	MailStore *store = [MailStore sharedStore];
	MailMessageInfo *m = message(@"Newsletter", @"<a@example.org>");
	PASS([store colorOfMessage: m] == 0, "a message has no color at first");
	[store setColor: 3 forMessage: m];
	PASS([store colorOfMessage: message(@"Newsletter", @"<a@example.org>")] == 3,
	    "the color follows the Message-ID, into any mailbox");
	PASS([store colorOfMessage: message(@"Newsletter", @"<b@example.org>")] == 0, "other messages keep none");
	[store setColor: 0 forMessage: m];
	PASS([store colorOfMessage: m] == 0, "None takes the color away");
	MailMessageInfo *noid = message(@"Someone", nil);
	[store setColor: 2 forMessage: noid];
	PASS([store colorOfMessage: noid] == 0, "a message without a Message-ID cannot keep a color");

	[[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
	[pool release];
	return 0;
}
