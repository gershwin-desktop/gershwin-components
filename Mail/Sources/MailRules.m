/* MailRules: rules for new mail (see MailRules.h). */
#import "MailRules.h"
#import "MailUtil.h"
#include <sys/stat.h>

static NSString *
rules_path(void)
{
	return [MailSupportDirectory() stringByAppendingPathComponent: @"Rules.plist"];
}

@implementation MailRule

- (id) init
{
	if ((self = [super init]) != nil)
		enabled = YES;
	return self;
}

- (void) dealloc
{
	[name release]; [account release]; [text release]; [mailbox release];
	[super dealloc];
}

+ (MailRule *) ruleWithPlist: (NSDictionary *)d
{
	MailRule *r = [[[MailRule alloc] init] autorelease];
	r->name = [[d objectForKey: @"Name"] copy];
	r->account = [[d objectForKey: @"Account"] length] ? [[d objectForKey: @"Account"] copy] : nil;
	r->text = [[d objectForKey: @"Contains"] copy];
	r->mailbox = [[d objectForKey: @"Mailbox"] length] ? [[d objectForKey: @"Mailbox"] copy] : nil;
	r->field = [[d objectForKey: @"Field"] intValue];
	r->action = [[d objectForKey: @"Action"] intValue];
	r->color = [[d objectForKey: @"Color"] intValue];
	r->enabled = [d objectForKey: @"Enabled"] == nil || [[d objectForKey: @"Enabled"] boolValue];
	return r;
}

- (NSDictionary *) plist
{
	return [NSDictionary dictionaryWithObjectsAndKeys:
	    name ? name : @"", @"Name", account ? account : @"", @"Account", text ? text : @"", @"Contains",
	    mailbox ? mailbox : @"", @"Mailbox", [NSNumber numberWithInt: field], @"Field",
	    [NSNumber numberWithInt: action], @"Action", [NSNumber numberWithInt: color], @"Color",
	    [NSNumber numberWithBool: enabled], @"Enabled", nil];
}

+ (NSArray *) loadRules
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[NSArray arrayWithContentsOfFile: rules_path()] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([d isKindOfClass: [NSDictionary class]])
			[r addObject: [MailRule ruleWithPlist: d]];
	return r;
}

+ (BOOL) saveRules: (NSArray *)rules
{
	NSMutableArray *a = [NSMutableArray array];
	NSEnumerator *e = [rules objectEnumerator];
	MailRule *r;
	while ((r = [e nextObject]) != nil)
		[a addObject: [r plist]];
	return [a writeToFile: rules_path() atomically: YES];
}

static BOOL
has(NSString *hay, NSString *needle)
{
	return hay != nil && [hay rangeOfString: needle options: NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
}

- (BOOL) matches: (MailMessageInfo *)m account: (NSString *)ident
{
	if (!enabled || [text length] == 0 || (account != nil && ![account isEqualToString: ident]))
		return NO;
	NSString *from = [NSString stringWithFormat: @"%@ %@", [m fromName] ? [m fromName] : @"", [m fromAddr] ? [m fromAddr] : @""];
	NSString *to = [NSString stringWithFormat: @"%@ %@", [m to] ? [m to] : @"", [m cc] ? [m cc] : @""];
	switch (field) {
	case MailRuleFrom: return has(from, text);
	case MailRuleTo: return has(to, text);
	case MailRuleSubject: return has([m subject], text);
	default: return has(from, text) || has(to, text) || has([m subject], text);
	}
}

- (BOOL) endsRun
{
	return action == MailRuleMove || action == MailRuleTrash;
}

- (NSString *) summary
{
	static NSString *fields[] = { @"From", @"To or Cc", @"Subject", @"From, To or Subject" };
	NSString *what;
	switch (action) {
	case MailRuleMove: what = [NSString stringWithFormat: @"Move to %@", mailbox ? MailDecodeMailboxName([mailbox UTF8String]) : @"?"]; break;
	case MailRuleCopy: what = [NSString stringWithFormat: @"Copy to %@", mailbox ? MailDecodeMailboxName([mailbox UTF8String]) : @"?"]; break;
	case MailRuleMarkRead: what = @"Mark as Read"; break;
	case MailRuleFlag: what = @"Flag"; break;
	case MailRuleColor:
		what = [NSString stringWithFormat: @"Color %@", color >= 1 && color <= (int)[MailMessageColorNames() count]
		    ? [MailMessageColorNames() objectAtIndex: color - 1] : @"?"];
		break;
	default: what = @"Move to Trash"; break;
	}
	return [NSString stringWithFormat: @"%@ contains “%@” → %@", fields[field <= 3 ? field : 3], text ? text : @"", what];
}

@end

NSArray *
MailMessageColorNames(void)
{
	return [NSArray arrayWithObjects: @"Red", @"Orange", @"Yellow", @"Green", @"Blue", @"Purple", @"Gray", nil];
}

NSArray *
MailRulesForAccount(NSString *ident)
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[MailRule loadRules] objectEnumerator];
	MailRule *rule;
	while ((rule = [e nextObject]) != nil)
		if (rule->enabled && (rule->account == nil || [rule->account isEqualToString: ident]))
			[r addObject: rule];
	return r;
}
