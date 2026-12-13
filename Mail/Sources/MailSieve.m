/* MailSieve: rules as Sieve over ManageSieve (see MailSieve.h). */
#import "MailSieve.h"
#import "MailRules.h"
#import "MailOAuth.h"
#import "MailUtil.h"
#include "MailTLS.h"
#include <libetpan/libetpan-config.h>
#include <libetpan/mailstream.h>
#include <libetpan/mailstream_helper.h>
#include <libetpan/mmapstring.h>

#define SIEVE_PORT 4190
#define TIMEOUT 30

static NSString *
sieve_string(NSString *s)
{
	NSString *e = [[s stringByReplacingOccurrencesOfString: @"\\" withString: @"\\\\"]
	    stringByReplacingOccurrencesOfString: @"\"" withString: @"\\\""];
	return [NSString stringWithFormat: @"\"%@\"", e];
}

/* a text for :matches: its own wildcards taken literally (RFC 5228 2.7.1) */
static NSString *
sieve_literal(NSString *t)
{
	return [[[t stringByReplacingOccurrencesOfString: @"\\" withString: @"\\\\"]
	    stringByReplacingOccurrencesOfString: @"*" withString: @"\\*"]
	    stringByReplacingOccurrencesOfString: @"?" withString: @"\\?"];
}

/* one condition as a Sieve test. The address fields are tried as headers ("Ann <ann@...>") and, where the text must
 * begin, end or be the whole, as addresses too, as Mail tries the name and the address of each */
static NSString *
sieve_test(NSDictionary *c)
{
	MailRuleField f = [[c objectForKey: @"Field"] intValue];
	MailRuleOperator op = [[c objectForKey: @"Operator"] intValue];
	NSString *t = [c objectForKey: @"Text"], *headers, *match, *value;
	switch (f) {
	case MailRuleFrom: headers = @"\"from\""; break;
	case MailRuleTo: headers = @"[\"to\", \"cc\"]"; break;
	case MailRuleSubject: headers = @"\"subject\""; break;
	default: headers = @"[\"from\", \"to\", \"cc\", \"subject\"]"; break;
	}
	switch (op) {
	case MailRuleBeginsWith: match = @":matches"; value = sieve_string([sieve_literal(t) stringByAppendingString: @"*"]); break;
	case MailRuleEndsWith: match = @":matches"; value = sieve_string([@"*" stringByAppendingString: sieve_literal(t)]); break;
	case MailRuleIsEqual: match = @":is"; value = sieve_string(t); break;
	default: match = @":contains"; value = sieve_string(t); break;
	}
	NSString *test = [NSString stringWithFormat: @"header %@ %@ %@", match, headers, value];
	if (op != MailRuleContains && op != MailRuleNotContains && f != MailRuleSubject) {
		NSString *addrs = f == MailRuleFrom ? @"\"from\"" : f == MailRuleTo ? @"[\"to\", \"cc\"]" : @"[\"from\", \"to\", \"cc\"]";
		test = [NSString stringWithFormat: @"anyof(%@, address %@ %@ %@)", test, match, addrs, value];
	}
	return op == MailRuleNotContains ? [@"not " stringByAppendingString: test] : test;
}

NSString *
MailSieveScript(NSArray *rules, NSString *account, NSArray *blocked, NSString *trashName)
{
	/* copy only when a rule copies: a server without the extension refuses a script that asks for it */
	BOOL copies = NO;
	NSEnumerator *ce = [rules objectEnumerator];
	MailRule *cr;
	while ((cr = [ce nextObject]) != nil) {
		if (cr->enabled && cr->action == MailRuleCopy && cr->mailbox != nil &&
		    (cr->account == nil || [cr->account isEqualToString: account])) {
			copies = YES;
		}
	}
	NSMutableString *s = [NSMutableString stringWithFormat:
	    @"# Mail's rules, put here by Mail (Mail > Rules > Put on Server). Changing them in Mail replaces this script.\n"
	    "require [\"fileinto\", \"imap4flags\"%@];\n\n", copies ? @", \"copy\"" : @""];
	NSString *trash = trashName ? MailDecodeMailboxName([trashName UTF8String]) : @"Trash";
	if ([blocked count]) {
		NSMutableArray *q = [NSMutableArray array];
		NSEnumerator *e = [blocked objectEnumerator];
		NSString *b;
		while ((b = [e nextObject]) != nil)
			[q addObject: sieve_string(b)];
		[s appendFormat: @"# blocked senders\nif address :is \"from\" [%@] {\n  fileinto %@;\n  stop;\n}\n\n",
		    [q componentsJoinedByString: @", "], sieve_string(trash)];
	}
	NSEnumerator *e = [rules objectEnumerator];
	MailRule *r;
	while ((r = [e nextObject]) != nil) {
		if (!r->enabled || ![r hasConditions] || (r->account != nil && ![r->account isEqualToString: account]))
			continue;
		/* a color and a sound are this computer's: the server has nothing to set or play */
		if (r->action == MailRuleColor || r->action == MailRuleSound)
			continue;
		NSMutableArray *tests = [NSMutableArray array];
		NSEnumerator *te = [r->conditions objectEnumerator];
		NSDictionary *tc;
		while ((tc = [te nextObject]) != nil) {
			[tests addObject: sieve_test(tc)];
		}
		NSString *cond = [tests count] == 1 ? [tests objectAtIndex: 0]
		    : [NSString stringWithFormat: @"%@(%@)", r->matchAll ? @"allof" : @"anyof", [tests componentsJoinedByString: @", "]];
		NSString *act;
		switch (r->action) {
		case MailRuleMove:
			if (r->mailbox == nil)
				continue;
			act = [NSString stringWithFormat: @"fileinto %@;\n  stop;", sieve_string(MailDecodeMailboxName([r->mailbox UTF8String]))];
			break;
		case MailRuleCopy:
			if (r->mailbox == nil)
				continue;
			/* RFC 3894: a copy there, and the message still where it was going */
			act = [NSString stringWithFormat: @"fileinto :copy %@;", sieve_string(MailDecodeMailboxName([r->mailbox UTF8String]))];
			break;
		case MailRuleMarkRead: act = @"addflag \"\\\\Seen\";"; break;
		case MailRuleFlag: act = @"addflag \"\\\\Flagged\";"; break;
		default: act = [NSString stringWithFormat: @"fileinto %@;\n  stop;", sieve_string(trash)]; break;
		}
		[s appendFormat: @"# %@\nif %@ {\n  %@\n}\n\n", [r summary], cond, act];
	}
	return s;
}

/* ---- ManageSieve ---- */

/* the lines of a response up to OK, NO or BYE; YES for OK. *last: that line. */
static BOOL
read_response(mailstream *st, MMAPString *buf, NSString **last, NSMutableArray *lines)
{
	for (;;) {
		char *l = mailstream_read_line_remove_eol(st, buf);
		if (l == NULL) {
			*last = NSLocalizedString(@"The connection was closed.", nil);
			return NO;
		}
		NSString *line = [NSString stringWithUTF8String: l];
		if (line == nil)
			line = @"";
		if (MailDebug())
			fprintf(stderr, "sieve S: %s\n", l);
		if ([line hasPrefix: @"OK"]) { *last = line; return YES; }
		if ([line hasPrefix: @"NO"] || [line hasPrefix: @"BYE"]) { *last = line; return NO; }
		[lines addObject: line];
	}
}

static BOOL
command(mailstream *st, NSString *cmd, BOOL private)
{
	if (MailDebug())
		fprintf(stderr, "sieve C: %s\n", private ? "<private data>" : [cmd UTF8String]);
	NSData *d = [[cmd stringByAppendingString: @"\r\n"] dataUsingEncoding: NSUTF8StringEncoding];
	return mailstream_write(st, [d bytes], [d length]) >= 0 && mailstream_flush(st) >= 0;
}

static BOOL
has_cap(NSArray *lines, NSString *cap)
{
	NSEnumerator *e = [lines objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil)
		if ([[l uppercaseString] hasPrefix: [NSString stringWithFormat: @"\"%@\"", cap]])
			return YES;
	return NO;
}

static NSString *
sasl_list(NSArray *lines)
{
	NSEnumerator *e = [lines objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil)
		if ([[l uppercaseString] hasPrefix: @"\"SASL\""])
			return [l uppercaseString];
	return @"";
}

BOOL
MailSieveUpload(MailAccount *a, NSString *script, NSString **err)
{
	char e[256];
	NSString *host = [a imapHost];
	/* ManageSieve is STARTTLS on 4190; a server answering TLS straight away is rare */
	mailstream *st = mail_tls_connect([host UTF8String], SIEVE_PORT, NO, TIMEOUT, e, sizeof(e));
	if (st == NULL) {
		*err = [NSString stringWithFormat: NSLocalizedString(@"%@ has no ManageSieve (port %d): %s", nil), host, SIEVE_PORT, e];
		return NO;
	}
	mailstream_low_set_timeout(mailstream_get_low(st), TIMEOUT);
	MMAPString *buf = mmap_string_new("");
	NSMutableArray *caps = [NSMutableArray array];
	NSString *last = nil;
	BOOL ok = read_response(st, buf, &last, caps);
	if (ok && has_cap(caps, @"STARTTLS")) {
		[caps removeAllObjects];
		ok = command(st, @"STARTTLS", NO) && read_response(st, buf, &last, caps);
		if (ok && mail_tls_starttls(st, [host UTF8String], e, sizeof(e)) != 0) {
			last = [NSString stringWithUTF8String: e];
			ok = NO;
		}
		[caps removeAllObjects];
		if (ok)	/* the capabilities again, now over TLS */
			ok = read_response(st, buf, &last, caps);
	} else if (ok && [a imapSecurity] != MailSecurityNone) {	/* no STARTTLS: the password would go in clear */
		last = NSLocalizedString(@"The server offers ManageSieve without TLS: Mail will not send the password that way.", nil);
		ok = NO;
	}
	if (ok) {
		NSString *sasl = sasl_list(caps), *resp = nil;
		NSMutableData *pl = [NSMutableData data];
		NSString *user = [a imapUser];
		if ([a usesOAuth]) {
			NSString *tok = [MailOAuth accessTokenForAccount: a error: err];
			if (tok == nil)
				ok = NO;
			else
				resp = [NSString stringWithFormat: @"AUTHENTICATE \"XOAUTH2\" \"%@\"", MailBase64([[NSString stringWithFormat:
				    @"user=%@\001auth=Bearer %@\001\001", user, tok] dataUsingEncoding: NSUTF8StringEncoding])];
		} else if ([sasl rangeOfString: @"PLAIN"].location != NSNotFound) {
			[pl appendBytes: "" length: 1];
			[pl appendData: [user dataUsingEncoding: NSUTF8StringEncoding]];
			[pl appendBytes: "" length: 1];
			[pl appendData: [[a password] ? [a password] : @"" dataUsingEncoding: NSUTF8StringEncoding]];
			resp = [NSString stringWithFormat: @"AUTHENTICATE \"PLAIN\" \"%@\"", MailBase64(pl)];
		} else {
			last = NSLocalizedString(@"The server's ManageSieve offers no login Mail knows (PLAIN).", nil);
			ok = NO;
		}
		NSMutableArray *ignore = [NSMutableArray array];
		if (ok)
			ok = command(st, resp, YES) && read_response(st, buf, &last, ignore);
	}
	if (ok) {
		NSData *body = [script dataUsingEncoding: NSUTF8StringEncoding];
		NSMutableArray *ignore = [NSMutableArray array];
		/* a literal: {length+}, then the script */
		ok = command(st, [NSString stringWithFormat: @"PUTSCRIPT \"mail\" {%lu+}", (unsigned long)[body length]], NO) &&
		    mailstream_write(st, [body bytes], [body length]) >= 0 && command(st, @"", NO) &&
		    read_response(st, buf, &last, ignore);
		if (ok)
			ok = command(st, @"SETACTIVE \"mail\"", NO) && read_response(st, buf, &last, ignore);
		if (ok) {
			command(st, @"LOGOUT", NO);
			read_response(st, buf, &last, ignore);
		}
	}
	if (!ok && *err == nil)
		*err = [NSString stringWithFormat: NSLocalizedString(@"%@ refused the rules: %@", nil), host, last ? last : @"no answer"];
	mmap_string_free(buf);
	mailstream_close(st);
	return ok;
}
