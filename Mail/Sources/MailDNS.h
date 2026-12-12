/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailDNS: the mail exchangers (MX) of a domain, to tell who keeps its mail. */
#ifndef MAIL_DNS_H
#define MAIL_DNS_H

#define MAIL_DNS_NAME_MAX 256

/* the MX host names of a DNS answer, most preferred first; the count, or -1 for a damaged answer */
int mail_dns_parse_mx(const unsigned char *answer, int length, char hosts[][MAIL_DNS_NAME_MAX], int max);

/* asks the system's resolver; blocks, so call it off the main thread; the count, or -1 */
int mail_dns_lookup_mx(const char *domain, char hosts[][MAIL_DNS_NAME_MAX], int max);

/* a service record (RFC 2782): where a protocol is offered for a domain */
struct mail_dns_srv {
	unsigned priority;
	unsigned port;
	char target[MAIL_DNS_NAME_MAX];	/* "." or empty: the domain does not offer it */
};

/* the SRV records of a DNS answer, lowest priority first; the count, or -1 for a damaged answer */
int mail_dns_parse_srv(const unsigned char *answer, int length, struct mail_dns_srv *records, int max);

/* asks for the SRV records of a name such as _imaps._tcp.example.org; blocks; the count, or -1 */
int mail_dns_lookup_srv(const char *name, struct mail_dns_srv *records, int max);

#endif
