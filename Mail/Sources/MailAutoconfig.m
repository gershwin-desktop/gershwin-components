/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailAutoconfig: finding the servers of a domain (see MailAutoconfig.h). */
#import "MailAutoconfig.h"
#import "MailAccount.h"
#import "MailOAuth.h"
#import "MailUtil.h"
#include "MailDNS.h"

#define LOOKUP_TIMEOUT 8

/* ---- the configuration file (clientConfig 1.1) ---- */

@interface MailConfigReader : NSObject
{
@public
	NSMutableArray *path;
	NSMutableString *text;
	NSMutableDictionary *server;	/* the server being read */
	NSMutableArray *imap, *smtp;
	NSString *provider;
}
@end

@implementation MailConfigReader
- (id) init
{
	if ((self = [super init]) != nil) {
		path = [[NSMutableArray alloc] init];
		text = [[NSMutableString alloc] init];
		imap = [[NSMutableArray alloc] init];
		smtp = [[NSMutableArray alloc] init];
	}
	return self;
}

- (void) dealloc
{
	[path release]; [text release]; [server release]; [imap release]; [smtp release]; [provider release];
	[super dealloc];
}

- (void) parser: (NSXMLParser *)p didStartElement: (NSString *)name namespaceURI: (NSString *)ns
    qualifiedName: (NSString *)q attributes: (NSDictionary *)attrs
{
	[path addObject: name];
	[text setString: @""];
	if (([name isEqualToString: @"incomingServer"] || [name isEqualToString: @"outgoingServer"]) && [path count] == 3) {
		[server release];
		server = [[NSMutableDictionary alloc] init];
		[server setObject: [NSString stringWithFormat: @"%@:%@", name, [[attrs objectForKey: @"type"] lowercaseString]]
		           forKey: @"kind"];
	}
}

- (void) parser: (NSXMLParser *)p foundCharacters: (NSString *)s
{
	[text appendString: s];
}

- (void) parser: (NSXMLParser *)p didEndElement: (NSString *)name namespaceURI: (NSString *)ns qualifiedName: (NSString *)q
{
	NSString *value = [text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (server != nil && [path count] == 4 && [value length] > 0 && [server objectForKey: name] == nil) {
		[server setObject: value forKey: name];
	} else if ([path count] == 3 && [name isEqualToString: @"displayName"] && provider == nil && [value length] > 0) {
		provider = [value copy];
	} else if (server != nil && [path count] == 3) {
		NSString *kind = [server objectForKey: @"kind"];
		if ([kind isEqualToString: @"incomingServer:imap"]) {
			[imap addObject: server];
		} else if ([kind isEqualToString: @"outgoingServer:smtp"]) {
			[smtp addObject: server];
		}
		DESTROY(server);
	}
	[path removeLastObject];
	[text setString: @""];
}
@end

/* the first server that keeps the connection private; a plain one only when there is no other */
static NSDictionary *
best_server(NSArray *servers)
{
	NSEnumerator *e = [servers objectEnumerator];
	NSDictionary *s;
	while ((s = [e nextObject]) != nil) {
		NSString *t = [[s objectForKey: @"socketType"] uppercaseString];
		if ([t isEqualToString: @"SSL"] || [t isEqualToString: @"TLS"] || [t isEqualToString: @"STARTTLS"]) {
			return s;
		}
	}
	return [servers count] ? [servers objectAtIndex: 0] : nil;
}

static MailSecurity
security_of(NSDictionary *s)
{
	NSString *t = [[s objectForKey: @"socketType"] uppercaseString];
	if ([t isEqualToString: @"STARTTLS"]) {
		return MailSecuritySTARTTLS;
	}
	if ([t isEqualToString: @"PLAIN"]) {
		return MailSecurityNone;
	}
	return MailSecurityTLS;
}

static NSString *
user_name(NSString *pattern, NSString *email)
{
	NSString *local = [[email componentsSeparatedByString: @"@"] objectAtIndex: 0];
	NSString *domain = [MailAutoconfig domainOfEmail: email];
	if (pattern == nil) {
		return email;
	}
	pattern = [pattern stringByReplacingOccurrencesOfString: @"%EMAILADDRESS%" withString: email];
	pattern = [pattern stringByReplacingOccurrencesOfString: @"%EMAILLOCALPART%" withString: local];
	return [pattern stringByReplacingOccurrencesOfString: @"%EMAILDOMAIN%" withString: domain ? domain : @""];
}

/* Microsoft's servers take OAuth only */
static void
settle_auth(MailAccount *a)
{
	if ([[[a imapHost] lowercaseString] isEqualToString: @"outlook.office365.com"]) {
		[a setAuth: MailAuthMicrosoft];
	}
}

@implementation MailAutoconfig

+ (NSString *) domainOfEmail: (NSString *)email
{
	NSRange at = [email rangeOfString: @"@" options: NSBackwardsSearch];
	if (at.location == NSNotFound || NSMaxRange(at) >= [email length]) {
		return nil;
	}
	return [[[email substringFromIndex: NSMaxRange(at)] stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
}

+ (BOOL) isGuessedAccount: (MailAccount *)account
{
	NSString *domain = [self domainOfEmail: [account email]];
	return domain != nil && ![MailAccount knowsServersForEmail: [account email]] &&
	    [[account imapHost] isEqualToString: [@"imap." stringByAppendingString: domain]];
}

+ (MailAccount *) accountForEmail: (NSString *)email fromConfig: (NSData *)xml
{
	if ([xml length] == 0) {
		return nil;
	}
	MailConfigReader *r = [[[MailConfigReader alloc] init] autorelease];
	NSXMLParser *p = [[[NSXMLParser alloc] initWithData: xml] autorelease];
	[p setDelegate: (id)r];
	if (![p parse]) {
		return nil;
	}
	NSDictionary *in = best_server(r->imap), *out = best_server(r->smtp);
	if (in == nil || [[in objectForKey: @"hostname"] length] == 0) {
		return nil;
	}
	MailAccount *a = [MailAccount accountForEmail: email];
	[a setImapHost: [in objectForKey: @"hostname"]];
	[a setImapPort: [in objectForKey: @"port"] ? [[in objectForKey: @"port"] intValue] : 993];
	[a setImapSecurity: security_of(in)];
	[a setImapUser: user_name([in objectForKey: @"username"], email)];
	if (out != nil && [[out objectForKey: @"hostname"] length] > 0) {
		[a setSmtpHost: [out objectForKey: @"hostname"]];
		[a setSmtpPort: [out objectForKey: @"port"] ? [[out objectForKey: @"port"] intValue] : 465];
		[a setSmtpSecurity: security_of(out)];
		[a setSmtpUser: user_name([out objectForKey: @"username"], email)];
	}
	settle_auth(a);
	return a;
}

+ (NSString *) baseDomainOfHost: (NSString *)host
{
	NSArray *labels = [[[host lowercaseString] stringByTrimmingCharactersInSet:
	    [NSCharacterSet characterSetWithCharactersInString: @". "]] componentsSeparatedByString: @"."];
	NSUInteger n = [labels count];
	if (n < 2) {
		return nil;
	}
	/* example.co.uk, example.com.au: a short second level under a country keeps three labels */
	NSString *second = [labels objectAtIndex: n - 2];
	NSUInteger keep = 2;
	if (n >= 3 && [[labels lastObject] length] == 2 &&
	    [[NSSet setWithObjects: @"co", @"com", @"net", @"org", @"ac", @"gov", @"edu", @"or", @"ne", nil] containsObject: second]) {
		keep = 3;
	}
	return [[labels subarrayWithRange: NSMakeRange(n - keep, keep)] componentsJoinedByString: @"."];
}

+ (MailAccount *) accountForEmail: (NSString *)email mailExchangers: (NSArray *)mx provider: (NSString **)provider
{
	NSEnumerator *e = [mx objectEnumerator];
	NSString *host;
	while ((host = [e nextObject]) != nil) {
		NSString *base = [self baseDomainOfHost: host];
		MailAccount *a = [MailAccount accountForEmail: email];
		/* the providers most domains of one's own use, known without asking further */
		if ([base isEqualToString: @"google.com"] || [base isEqualToString: @"googlemail.com"]) {
			[a setImapHost: @"imap.gmail.com"];
			[a setSmtpHost: @"smtp.gmail.com"];
			*provider = @"Google";
			return a;
		}
		if ([base isEqualToString: @"outlook.com"]) {
			[a setImapHost: @"outlook.office365.com"];
			[a setSmtpHost: @"smtp.office365.com"];
			[a setSmtpPort: 587];
			[a setSmtpSecurity: MailSecuritySTARTTLS];
			settle_auth(a);
			*provider = @"Microsoft";
			return a;
		}
		if ([base isEqualToString: @"messagingengine.com"]) {
			[a setImapHost: @"imap.fastmail.com"];
			[a setSmtpHost: @"smtp.fastmail.com"];
			*provider = @"Fastmail";
			return a;
		}
		if ([base isEqualToString: @"icloud.com"]) {
			MailAccount *c = [MailAccount accountForEmail: @"x@icloud.com"];
			[a setImapHost: [c imapHost]];
			[a setSmtpHost: [c smtpHost]];
			[a setSmtpPort: [c smtpPort]];
			[a setSmtpSecurity: [c smtpSecurity]];
			*provider = @"iCloud";
			return a;
		}
	}
	return nil;
}

static NSData *
fetch(NSString *url)
{
	int status = 0;
	NSString *err = nil;
	NSData *d = MailHTTPSGet(url, LOOKUP_TIMEOUT, &status, &err);
	if (MailDebug()) {
		fprintf(stderr, "mail: autoconfig %s: %d %s\n", [url UTF8String], status, err ? [err UTF8String] : "");
	}
	return status == 200 ? d : nil;
}

static MailAccount *
from_srv(NSString *email, NSString *domain)
{
	struct mail_dns_srv r[4];
	MailAccount *a = [MailAccount accountForEmail: email];
	NSString *name = [@"_imaps._tcp." stringByAppendingString: domain];
	int n = mail_dns_lookup_srv([name UTF8String], r, 4);
	MailSecurity sec = MailSecurityTLS;
	if (n <= 0 || r[0].target[0] == '\0' || strcmp(r[0].target, ".") == 0) {
		name = [@"_imap._tcp." stringByAppendingString: domain];
		n = mail_dns_lookup_srv([name UTF8String], r, 4);
		sec = MailSecuritySTARTTLS;
	}
	if (n <= 0 || r[0].target[0] == '\0' || strcmp(r[0].target, ".") == 0) {
		return nil;
	}
	[a setImapHost: [NSString stringWithUTF8String: r[0].target]];
	[a setImapPort: r[0].port];
	[a setImapSecurity: sec];
	name = [@"_submissions._tcp." stringByAppendingString: domain];
	n = mail_dns_lookup_srv([name UTF8String], r, 4);
	sec = MailSecurityTLS;
	if (n <= 0 || r[0].target[0] == '\0' || strcmp(r[0].target, ".") == 0) {
		name = [@"_submission._tcp." stringByAppendingString: domain];
		n = mail_dns_lookup_srv([name UTF8String], r, 4);
		sec = MailSecuritySTARTTLS;
	}
	if (n > 0 && r[0].target[0] != '\0' && strcmp(r[0].target, ".") != 0) {
		[a setSmtpHost: [NSString stringWithUTF8String: r[0].target]];
		[a setSmtpPort: r[0].port];
		[a setSmtpSecurity: sec];
	}
	settle_auth(a);
	return a;
}

+ (MailAccount *) discoverAccountForEmail: (NSString *)email source: (NSString **)source
{
	NSString *domain = [self domainOfEmail: email];
	MailAccount *a;
	NSString *provider = nil;
	if ([domain length] == 0 || [domain rangeOfString: @"."].location == NSNotFound) {
		return nil;
	}
	/* the domain's own word first, then the providers' database, then DNS */
	a = [self accountForEmail: email fromConfig:
	    fetch([NSString stringWithFormat: @"https://autoconfig.%@/mail/config-v1.1.xml", domain])];
	if (a == nil) {
		a = [self accountForEmail: email fromConfig:
		    fetch([NSString stringWithFormat: @"https://%@/.well-known/autoconfig/mail/config-v1.1.xml", domain])];
	}
	if (a != nil) {
		*source = domain;
		return a;
	}
	a = [self accountForEmail: email fromConfig:
	    fetch([NSString stringWithFormat: @"https://autoconfig.thunderbird.net/v1.1/%@", domain])];
	if (a != nil) {
		*source = @"the mail provider database";
		return a;
	}
	a = from_srv(email, domain);
	if (a != nil) {
		*source = @"the domain's service records";
		return a;
	}
	char hosts[8][MAIL_DNS_NAME_MAX];
	NSMutableArray *mx = [NSMutableArray array];
	int i, n = mail_dns_lookup_mx([domain UTF8String], hosts, 8);
	for (i = 0; i < n; i++) {
		[mx addObject: [NSString stringWithUTF8String: hosts[i]]];
	}
	a = [self accountForEmail: email mailExchangers: mx provider: &provider];
	if (a != nil) {
		*source = provider;
		return a;
	}
	/* whoever receives the mail likely keeps it: the database entry of the exchanger's domain */
	NSString *base = [mx count] ? [self baseDomainOfHost: [mx objectAtIndex: 0]] : nil;
	if (base != nil && ![base isEqualToString: domain]) {
		a = [self accountForEmail: email fromConfig:
		    fetch([NSString stringWithFormat: @"https://autoconfig.thunderbird.net/v1.1/%@", base])];
		if (a != nil) {
			*source = base;
			return a;
		}
	}
	return nil;
}

@end
