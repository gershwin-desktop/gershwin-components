/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Finding the servers of a domain Mail does not know: the configuration file, the mail
   exchangers, and the DNS answers they come in. No network. */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MailAccount.h"
#import "MailAutoconfig.h"
#include "MailDNS.h"

static NSData *
xml(NSString *s)
{
	return [s dataUsingEncoding: NSUTF8StringEncoding];
}

/* a DNS answer: header, the question, then records of the given type and data */
static NSData *
dns_answer(NSString *qname, unsigned type, NSArray *rdatas)
{
	NSMutableData *d = [NSMutableData data];
	unsigned char h[12] = { 0x12, 0x34, 0x81, 0x80, 0, 1, 0, (unsigned char)[rdatas count], 0, 0, 0, 0 };
	unsigned char tail[4] = { 0, (unsigned char)type, 0, 1 };
	[d appendBytes: h length: 12];
	NSEnumerator *e = [[qname componentsSeparatedByString: @"."] objectEnumerator];
	NSString *label;
	while ((label = [e nextObject]) != nil) {
		unsigned char n = (unsigned char)[label length];
		[d appendBytes: &n length: 1];
		[d appendData: [label dataUsingEncoding: NSASCIIStringEncoding]];
	}
	[d appendBytes: "" length: 1];
	[d appendBytes: tail length: 4];
	NSEnumerator *r = [rdatas objectEnumerator];
	NSData *rd;
	while ((rd = [r nextObject]) != nil) {
		/* the name points back at the question (offset 12) */
		unsigned char rr[12] = { 0xc0, 12, 0, (unsigned char)type, 0, 1, 0, 0, 1, 0x2c,
		    (unsigned char)([rd length] >> 8), (unsigned char)[rd length] };
		[d appendBytes: rr length: 12];
		[d appendData: rd];
	}
	return d;
}

static NSData *
name_bytes(NSString *name)
{
	NSMutableData *d = [NSMutableData data];
	NSEnumerator *e = [[name componentsSeparatedByString: @"."] objectEnumerator];
	NSString *label;
	while ((label = [e nextObject]) != nil) {
		if ([label length] == 0) {
			continue;
		}
		unsigned char n = (unsigned char)[label length];
		[d appendBytes: &n length: 1];
		[d appendData: [label dataUsingEncoding: NSASCIIStringEncoding]];
	}
	[d appendBytes: "" length: 1];
	return d;
}

static NSData *
mx(unsigned pref, NSString *host)
{
	unsigned char p[2] = { (unsigned char)(pref >> 8), (unsigned char)pref };
	NSMutableData *d = [NSMutableData dataWithBytes: p length: 2];
	[d appendData: name_bytes(host)];
	return d;
}

static NSData *
srv(unsigned prio, unsigned port, NSString *host)
{
	unsigned char p[6] = { (unsigned char)(prio >> 8), (unsigned char)prio, 0, 0, (unsigned char)(port >> 8), (unsigned char)port };
	NSMutableData *d = [NSMutableData dataWithBytes: p length: 6];
	[d appendData: name_bytes(host)];
	return d;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSString *provider = nil;

	PASS_EQUAL([MailAutoconfig domainOfEmail: @"Jane@Example.NET"], @"example.net", "the domain of an address, in lower case");
	PASS([MailAutoconfig domainOfEmail: @"admin"] == nil, "no @, no domain");
	PASS([MailAutoconfig isGuessedAccount: [MailAccount accountForEmail: @"jane@example.org"]],
	    "an unknown domain gets the guess imap.<domain>");
	PASS(![MailAutoconfig isGuessedAccount: [MailAccount accountForEmail: @"jane@gmail.com"]], "a known one does not");

	/* the configuration file of a domain or of the providers' database */
	NSString *config = @"<?xml version=\"1.0\"?><clientConfig version=\"1.1\"><emailProvider id=\"example.org\">"
	    "<domain>example.org</domain><displayName>Example Mail</displayName>"
	    "<incomingServer type=\"pop3\"><hostname>pop.example.org</hostname><port>995</port><socketType>SSL</socketType></incomingServer>"
	    "<incomingServer type=\"imap\"><hostname>plain.example.org</hostname><port>143</port><socketType>plain</socketType>"
	    "<username>%EMAILADDRESS%</username></incomingServer>"
	    "<incomingServer type=\"imap\"><hostname>mail.example.org</hostname><port>143</port><socketType>STARTTLS</socketType>"
	    "<username>%EMAILLOCALPART%</username></incomingServer>"
	    "<outgoingServer type=\"smtp\"><hostname>smtp.example.org</hostname><port>587</port><socketType>STARTTLS</socketType>"
	    "<username>%EMAILADDRESS%</username></outgoingServer></emailProvider></clientConfig>";
	MailAccount *a = [MailAutoconfig accountForEmail: @"jane@example.org" fromConfig: xml(config)];
	PASS_EQUAL([a imapHost], @"mail.example.org", "the IMAP server that keeps the connection private, not POP or plain");
	PASS([a imapPort] == 143 && [a imapSecurity] == MailSecuritySTARTTLS, "with its port and STARTTLS");
	PASS_EQUAL([a imapUser], @"jane", "the user name follows the file's pattern");
	PASS_EQUAL([a smtpHost], @"smtp.example.org", "the outgoing server");
	PASS([a smtpPort] == 587 && [a smtpSecurity] == MailSecuritySTARTTLS, "with its port and STARTTLS");
	PASS_EQUAL([a smtpUser], @"jane@example.org", "and its user name");
	PASS([MailAutoconfig accountForEmail: @"jane@example.org" fromConfig: xml(@"<html><body>Not found</body></html>")] == nil,
	    "a page that is no configuration gives nothing");
	PASS([MailAutoconfig accountForEmail: @"jane@example.org" fromConfig: nil] == nil, "no answer gives nothing");
	a = [MailAutoconfig accountForEmail: @"jane@example.org" fromConfig: xml(@"<clientConfig><emailProvider>"
	    "<incomingServer type=\"imap\"><hostname>outlook.office365.com</hostname><port>993</port><socketType>SSL</socketType>"
	    "</incomingServer></emailProvider></clientConfig>")];
	PASS([a auth] == MailAuthMicrosoft && [a imapSecurity] == MailSecurityTLS, "Microsoft's server signs in with Microsoft");

	/* who receives the mail */
	PASS_EQUAL([MailAutoconfig baseDomainOfHost: @"aspmx.l.google.com."], @"google.com", "an exchanger's domain");
	PASS_EQUAL([MailAutoconfig baseDomainOfHost: @"mx1.mail.example.co.uk"], @"example.co.uk", "under a country's second level");
	a = [MailAutoconfig accountForEmail: @"jane@example.net"
	                     mailExchangers: @[@"aspmx.l.google.com", @"alt1.aspmx.l.google.com"] provider: &provider];
	PASS_EQUAL([a imapHost], @"imap.gmail.com", "a domain whose mail Google receives uses Google's IMAP server");
	PASS_EQUAL([a smtpHost], @"smtp.gmail.com", "and Google's SMTP server");
	PASS_EQUAL(provider, @"Google", "saying it is Google");
	PASS_EQUAL([a imapUser], @"jane@example.net", "signing in with the whole address");
	PASS([MailAccount isGoogleHosted: [a email] imapHost: [a imapHost]], "so the app password rules apply");
	a = [MailAutoconfig accountForEmail: @"jane@example.org" mailExchangers: @[@"smtp.google.com"] provider: &provider];
	PASS_EQUAL([a imapHost], @"imap.gmail.com", "also with Google's newer single exchanger");
	a = [MailAutoconfig accountForEmail: @"jane@example.org"
	                     mailExchangers: @[@"example-org.mail.protection.outlook.com"] provider: &provider];
	PASS([[a imapHost] isEqualToString: @"outlook.office365.com"] && [a auth] == MailAuthMicrosoft,
	    "Microsoft 365 uses Microsoft's servers and sign-in");
	a = [MailAutoconfig accountForEmail: @"jane@example.org"
	                     mailExchangers: @[@"in1-smtp.messagingengine.com"] provider: &provider];
	PASS_EQUAL([a imapHost], @"imap.fastmail.com", "Fastmail");
	PASS([MailAutoconfig accountForEmail: @"jane@example.org" mailExchangers: @[@"mx.example.org"] provider: &provider] == nil,
	    "a domain that receives its own mail is not guessed from the exchangers");

	/* the DNS answers */
	char hosts[8][MAIL_DNS_NAME_MAX];
	NSData *ans = dns_answer(@"example.net", 15, @[mx(10, @"alt1.aspmx.l.google.com"), mx(1, @"aspmx.l.google.com")]);
	int n = mail_dns_parse_mx([ans bytes], (int)[ans length], hosts, 8);
	PASS(n == 2, "both exchangers are read");
	PASS(n == 2 && strcmp(hosts[0], "aspmx.l.google.com") == 0, "the most preferred first");
	PASS(mail_dns_parse_mx([ans bytes], 20, hosts, 8) == -1, "a cut answer is refused");
	struct mail_dns_srv recs[4];
	ans = dns_answer(@"_imaps._tcp.example.org", 33, @[srv(10, 993, @"imap.example.org")]);
	n = mail_dns_parse_srv([ans bytes], (int)[ans length], recs, 4);
	PASS(n == 1 && recs[0].port == 993 && strcmp(recs[0].target, "imap.example.org") == 0, "a service record gives host and port");

	[pool release];
	return 0;
}
