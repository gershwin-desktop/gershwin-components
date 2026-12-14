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
	[name release]; [account release]; [conditions release]; [mailbox release]; [sound release];
	[super dealloc];
}

+ (MailRule *) ruleWithPlist: (NSDictionary *)d
{
	MailRule *r = [[[MailRule alloc] init] autorelease];
	r->name = [[d objectForKey: @"Name"] copy];
	r->account = [[d objectForKey: @"Account"] length] ? [[d objectForKey: @"Account"] copy] : nil;
	r->mailbox = [[d objectForKey: @"Mailbox"] length] ? [[d objectForKey: @"Mailbox"] copy] : nil;
	/* a rule of one condition, as they all were, has its field and text at the top */
	NSMutableArray *conds = [NSMutableArray array];
	NSEnumerator *ce = [[d objectForKey: @"Conditions"] objectEnumerator];
	NSDictionary *c;
	while ((c = [ce nextObject]) != nil) {
		if ([c isKindOfClass: [NSDictionary class]]) {
			[conds addObject: MailRuleCondition([[c objectForKey: @"Field"] intValue], [[c objectForKey: @"Operator"] intValue],
			    [c objectForKey: @"Text"])];
		}
	}
	if ([conds count] == 0) {
		[conds addObject: MailRuleCondition([[d objectForKey: @"Field"] intValue], MailRuleContains, [d objectForKey: @"Contains"])];
	}
	r->conditions = [conds copy];
	r->matchAll = [[d objectForKey: @"MatchAll"] boolValue];
	r->action = [[d objectForKey: @"Action"] intValue];
	r->color = [[d objectForKey: @"Color"] intValue];
	r->sound = [[d objectForKey: @"Sound"] length] ? [[d objectForKey: @"Sound"] copy] : nil;
	r->enabled = [d objectForKey: @"Enabled"] == nil || [[d objectForKey: @"Enabled"] boolValue];
	return r;
}

+ (MailRule *) ruleFromSenderOf: (MailMessageInfo *)m account: (NSString *)ident
{
	if ([[m fromAddr] length] == 0) {
		return nil;
	}
	MailRule *r = [[[MailRule alloc] init] autorelease];
	r->account = [ident copy];
	r->conditions = [[NSArray arrayWithObject: MailRuleCondition(MailRuleFrom, MailRuleIsEqual, [m fromAddr])] retain];
	r->action = MailRuleMove;
	return r;
}

- (NSDictionary *) plist
{
	/* the first condition at the top as well, as a rule was kept before there could be several */
	NSDictionary *first = [conditions count] ? [conditions objectAtIndex: 0] : MailRuleCondition(MailRuleFrom, MailRuleContains, @"");
	return [NSDictionary dictionaryWithObjectsAndKeys:
	    name ? name : @"", @"Name", account ? account : @"", @"Account", [first objectForKey: @"Text"], @"Contains",
	    mailbox ? mailbox : @"", @"Mailbox", [first objectForKey: @"Field"], @"Field",
	    conditions ? conditions : [NSArray array], @"Conditions", [NSNumber numberWithBool: matchAll], @"MatchAll",
	    [NSNumber numberWithInt: action], @"Action", [NSNumber numberWithInt: color], @"Color",
	    sound ? sound : @"", @"Sound", [NSNumber numberWithBool: enabled], @"Enabled", nil];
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

/* folded up front: GNUstep base finds nothing when case and diacritic insensitive search are combined */
static NSString *
folded(NSString *s)
{
	return [s stringByFoldingWithOptions: NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale: nil];
}

static BOOL
has(NSString *hay, NSString *needle)
{
	return hay != nil && [folded(hay) rangeOfString: folded(needle)].location != NSNotFound;
}

/* one value against a condition's text; a name and address are each tried, so "begins with ann" finds Ann and
 * ann@... alike */
static BOOL
meets(NSString *value, MailRuleOperator op, NSString *t)
{
	NSString *v = [(value ? value : @"") stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	switch (op) {
	case MailRuleNotContains: return !has(v, t);
	case MailRuleBeginsWith: return [folded(v) hasPrefix: folded(t)];
	case MailRuleEndsWith: return [folded(v) hasSuffix: folded(t)];
	case MailRuleIsEqual: return [folded(v) isEqualToString: folded(t)];
	default: return has(v, t);
	}
}

/* the values a field stands for: each address of To and Cc on its own, for begins/ends/is */
static NSArray *
values_of(MailMessageInfo *m, MailRuleField field)
{
	NSMutableArray *v = [NSMutableArray array];
	if (field == MailRuleFrom || field == MailRuleAny) {
		[v addObject: [m fromName] ? [m fromName] : @""];
		[v addObject: [m fromAddr] ? [m fromAddr] : @""];
	}
	if (field == MailRuleTo || field == MailRuleAny) {
		NSMutableArray *list = [NSMutableArray arrayWithArray: MailSplitAddresses([m to])];
		[list addObjectsFromArray: MailSplitAddresses([m cc])];
		NSEnumerator *e = [list objectEnumerator];
		NSString *a;
		while ((a = [e nextObject]) != nil) {
			[v addObject: a];
			[v addObject: MailAddressPart(a)];
		}
		if ([list count] == 0) {
			[v addObject: @""];
		}
	}
	if (field == MailRuleSubject || field == MailRuleAny) {
		[v addObject: [m subject] ? [m subject] : @""];
	}
	return v;
}

/* a condition is met when one of the field's values meets it; "does not contain" when none contains the text */
static BOOL
condition_met(NSDictionary *c, MailMessageInfo *m)
{
	MailRuleOperator op = [[c objectForKey: @"Operator"] intValue];
	NSString *t = [c objectForKey: @"Text"];
	NSEnumerator *e = [values_of(m, [[c objectForKey: @"Field"] intValue]) objectEnumerator];
	NSString *v;
	if (op == MailRuleNotContains) {
		while ((v = [e nextObject]) != nil) {
			if (has(v, t)) {
				return NO;
			}
		}
		return YES;
	}
	while ((v = [e nextObject]) != nil) {
		if (meets(v, op, t)) {
			return YES;
		}
	}
	return NO;
}

- (BOOL) hasConditions
{
	NSEnumerator *e = [conditions objectEnumerator];
	NSDictionary *c;
	if ([conditions count] == 0) {
		return NO;
	}
	while ((c = [e nextObject]) != nil) {
		if ([[c objectForKey: @"Text"] length] == 0) {
			return NO;
		}
	}
	return YES;
}

- (BOOL) matches: (MailMessageInfo *)m account: (NSString *)ident
{
	if (!enabled || ![self hasConditions] || (account != nil && ![account isEqualToString: ident])) {
		return NO;
	}
	NSEnumerator *e = [conditions objectEnumerator];
	NSDictionary *c;
	while ((c = [e nextObject]) != nil) {
		BOOL met = condition_met(c, m);
		if (met && !matchAll) {
			return YES;
		}
		if (!met && matchAll) {
			return NO;
		}
	}
	return matchAll;
}

- (BOOL) endsRun
{
	return action == MailRuleMove || action == MailRuleTrash;
}

- (NSString *) summary
{
	NSString *what;
	switch (action) {
	case MailRuleMove: what = [NSString stringWithFormat: NSLocalizedString(@"Move to %@", nil), mailbox ? MailDecodeMailboxName([mailbox UTF8String]) : @"?"]; break;
	case MailRuleCopy: what = [NSString stringWithFormat: NSLocalizedString(@"Copy to %@", nil), mailbox ? MailDecodeMailboxName([mailbox UTF8String]) : @"?"]; break;
	case MailRuleMarkRead: what = NSLocalizedString(@"Mark as Read", nil); break;
	case MailRuleFlag: what = NSLocalizedString(@"Flag", nil); break;
	case MailRuleColor:
		what = [NSString stringWithFormat: NSLocalizedString(@"Color %@", nil), color >= 1 && color <= (int)[MailMessageColorNames() count]
		    ? [MailMessageColorNames() objectAtIndex: color - 1] : @"?"];
		break;
	case MailRuleSound: what = [NSString stringWithFormat: NSLocalizedString(@"Play %@", nil), sound ? sound : @"?"]; break;
	default: what = NSLocalizedString(@"Move to Trash", nil); break;
	}
	NSArray *fields = MailRuleFieldNames(), *ops = MailRuleOperatorNames();
	NSMutableArray *parts = [NSMutableArray array];
	NSEnumerator *e = [conditions objectEnumerator];
	NSDictionary *c;
	while ((c = [e nextObject]) != nil) {
		NSUInteger f = [[c objectForKey: @"Field"] unsignedIntValue], o = [[c objectForKey: @"Operator"] unsignedIntValue];
		[parts addObject: [NSString stringWithFormat: @"%@ %@ “%@”", [fields objectAtIndex: f < [fields count] ? f : 3],
		    [[ops objectAtIndex: o < [ops count] ? o : 0] lowercaseString], [c objectForKey: @"Text"]]];
	}
	return [NSString stringWithFormat: @"%@ → %@", [parts componentsJoinedByString: matchAll ? NSLocalizedString(@" and ", nil) : NSLocalizedString(@" or ", nil)], what];
}

@end

NSDictionary *
MailRuleCondition(MailRuleField field, MailRuleOperator op, NSString *text)
{
	return [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: field], @"Field",
	    [NSNumber numberWithInt: op], @"Operator", text ? text : @"", @"Text", nil];
}

NSArray *
MailRuleFieldNames(void)
{
	return [NSArray arrayWithObjects: NSLocalizedString(@"From", nil), NSLocalizedString(@"To or Cc", nil), NSLocalizedString(@"Subject", nil), NSLocalizedString(@"From, To or Subject", nil), nil];
}

NSArray *
MailRuleOperatorNames(void)
{
	return [NSArray arrayWithObjects: NSLocalizedString(@"Contains", nil), NSLocalizedString(@"Does Not Contain", nil), NSLocalizedString(@"Begins With", nil), NSLocalizedString(@"Ends With", nil), NSLocalizedString(@"Is Equal To", nil), nil];
}

NSArray *
MailMessageColorNames(void)
{
	return [NSArray arrayWithObjects: NSLocalizedString(@"Red", nil), NSLocalizedString(@"Orange", nil), NSLocalizedString(@"Yellow", nil), NSLocalizedString(@"Green", nil), NSLocalizedString(@"Blue", nil), NSLocalizedString(@"Purple", nil), NSLocalizedString(@"Gray", nil), nil];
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
