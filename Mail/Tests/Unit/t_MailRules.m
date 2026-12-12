/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailRules.m - a rule that gives new mail a color, and the colors the
 * index keeps for messages by their Message-ID.  Headless; run with
 * MAILAPP_SUPPORT_DIR set to an empty directory. Also rules of several
 * conditions, each operator, and the sound action. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailRules.h"
#import "MailSieve.h"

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
	r->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleFrom, MailRuleContains, @"Newsletter")] retain];
	r->action = MailRuleColor;
	r->color = 6;
	MailRule *back = [MailRule ruleWithPlist: [r plist]];
	PASS(back->action == MailRuleColor && back->color == 6, "the color survives saving the rule");
	PASS_EQUAL([back summary], @"From contains “Newsletter” → Color Purple", "the list names the color");
	PASS(![back endsRun], "a color leaves the rules after it to run");
	PASS([back matches: message(@"Newsletter", @"<a@example.org>") account: @"x"], "the rule finds its mail");
	MailRule *anyCase = [[[MailRule alloc] init] autorelease];
	anyCase->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleFrom, MailRuleContains, @"zoe")] retain];
	PASS([anyCase matches: message(@"Weekly from Zo\u00EB", @"<z@example.org>") account: @"x"],
	    "contains ignores case and accents");

	MailRule *c = [[[MailRule alloc] init] autorelease];
	c->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleSubject, MailRuleContains, @"invoice")] retain];
	c->action = MailRuleCopy;
	c->mailbox = [@"Receipts" retain];
	MailRule *cb = [MailRule ruleWithPlist: [c plist]];
	PASS(cb->action == MailRuleCopy && [cb->mailbox isEqualToString: @"Receipts"], "a copy keeps its mailbox when saved");
	PASS_EQUAL([cb summary], @"Subject contains “invoice” → Copy to Receipts", "the list says where the copy goes");
	PASS(![cb endsRun], "a copy leaves the message where it is, for the rules after it");

	/* several conditions, and more than "contains" */
	MailMessageInfo *msg = message(@"Ann Example", @"<c@example.org>");
	msg->fromAddr = [@"ann@example.org" retain];
	msg->to = [@"Team <team@lists.example.net>, bob@example.org" retain];
	msg->subject = [@"[team] Weekly report" retain];
	MailRule *m2 = [[[MailRule alloc] init] autorelease];
	m2->conditions = [[NSArray arrayWithObjects: MailRuleCondition(MailRuleFrom, MailRuleBeginsWith, @"ann"),
	    MailRuleCondition(MailRuleSubject, MailRuleNotContains, @"report"), nil] retain];
	m2->action = MailRuleFlag;
	PASS([m2 matches: msg account: @"x"], "any: one condition met is enough");
	m2->matchAll = YES;
	PASS(![m2 matches: msg account: @"x"], "all: one condition not met is too many");
	MailRule *m3 = [MailRule ruleWithPlist: [m2 plist]];
	PASS(m3->matchAll && [m3->conditions count] == 2, "the conditions and all/any survive saving the rule");
	PASS_EQUAL([m3 summary], @"From begins with “ann” and Subject does not contain “report” → Flag",
	    "the list joins the conditions");
	PASS([[m3->conditions objectAtIndex: 0] isEqual: MailRuleCondition(MailRuleFrom, MailRuleBeginsWith, @"ann")],
	    "each condition keeps its field, operator and text");
	PASS([[[MailRule alloc] autorelease] init] != nil, "a new rule can be made");
	MailRule *one = [[[MailRule alloc] init] autorelease];
	one->action = MailRuleMarkRead;
	one->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleTo, MailRuleEndsWith, @"lists.example.net")] retain];
	PASS([one matches: msg account: @"x"], "ends with: one of the To addresses");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleTo, MailRuleIsEqual, @"BOB@example.org")]);
	PASS([one matches: msg account: @"x"], "is equal to: an address on its own, case ignored");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleTo, MailRuleIsEqual, @"example.org")]);
	PASS(![one matches: msg account: @"x"], "and only the whole of it");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleSubject, MailRuleBeginsWith, @"[TEAM]")]);
	PASS([one matches: msg account: @"x"], "begins with: the subject's start");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleTo, MailRuleNotContains, @"carol")]);
	PASS([one matches: msg account: @"x"], "does not contain: none of the addresses has it");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleTo, MailRuleNotContains, @"bob")]);
	PASS(![one matches: msg account: @"x"], "one that has it is enough to fail");
	ASSIGN(one->conditions, [NSArray arrayWithObject: MailRuleCondition(MailRuleSubject, MailRuleContains, @"")]);
	PASS(![one hasConditions] && ![one matches: msg account: @"x"], "a condition without text matches nothing");
	NSDictionary *old = [NSDictionary dictionaryWithObjectsAndKeys: @"Old", @"Name", @"bob", @"Contains",
	    [NSNumber numberWithInt: MailRuleTo], @"Field", [NSNumber numberWithInt: MailRuleMarkRead], @"Action", nil];
	MailRule *legacy = [MailRule ruleWithPlist: old];
	PASS([legacy->conditions count] == 1 && !legacy->matchAll && [legacy matches: msg account: @"x"],
	    "a rule saved before there were conditions still works");
	MailRule *snd = [[[MailRule alloc] init] autorelease];
	snd->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleFrom, MailRuleContains, @"ann")] retain];
	snd->action = MailRuleSound;
	snd->sound = [@"Ping" retain];
	MailRule *sb = [MailRule ruleWithPlist: [snd plist]];
	PASS(sb->action == MailRuleSound && [sb->sound isEqualToString: @"Ping"] && ![sb endsRun], "a sound is kept and lets rules go on");
	PASS_EQUAL([sb summary], @"From contains “ann” → Play Ping", "the list names the sound");

	MailRule *made = [MailRule ruleFromSenderOf: msg account: @"acct1"];
	PASS(made != nil && [made->account isEqualToString: @"acct1"] && made->action == MailRuleMove,
	    "Make Rule from Sender: a move, for the message's account");
	PASS([made matches: msg account: @"acct1"] && ![made matches: message(@"Ann Other", @"<d@example.org>") account: @"acct1"],
	    "for mail from that address only");
	PASS([MailRule ruleFromSenderOf: message(nil, nil) account: @"x"] != nil, "a sender without a name will do");

	/* the same rules on the server */
	NSString *script = MailSieveScript([NSArray arrayWithObjects: m3, snd, nil], @"x", nil, @"Trash");
	PASS([script rangeOfString: @"if allof(anyof(header :matches \"from\" \"ann*\", address :matches \"from\" \"ann*\"), "
	    @"not header :contains \"subject\" \"report\")"].location != NSNotFound, "Sieve: all of the conditions, each its test");
	PASS([script rangeOfString: @"Play"].location == NSNotFound, "a sound stays on this computer");
	MailRule *wild = [[[MailRule alloc] init] autorelease];
	wild->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleSubject, MailRuleEndsWith, @"50%*off?")] retain];
	wild->action = MailRuleFlag;
	NSString *ws = MailSieveScript([NSArray arrayWithObject: wild], @"x", nil, @"Trash");
	PASS([ws rangeOfString: @"header :matches \"subject\" \"*50%\\\\*off\\\\?\""].location != NSNotFound,
	    "Sieve: the text's own wildcards are taken as they are");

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
