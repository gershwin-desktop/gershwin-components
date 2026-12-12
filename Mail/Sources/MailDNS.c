/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailDNS: MX records read with res_query and dn_expand, which every
   supported system has (OpenBSD has no ns_initparse, so the answer is
   walked here). */
#include "MailDNS.h"
#include <sys/types.h>
#include <netinet/in.h>
#include <arpa/nameser.h>
#include <resolv.h>
#include <string.h>

#define DNS_HEADER 12
#define DNS_TYPE_MX 15
#define DNS_TYPE_SRV 33
#define DNS_CLASS_IN 1

static unsigned
get16(const unsigned char *p)
{
	return ((unsigned)p[0] << 8) | p[1];
}

int
mail_dns_parse_mx(const unsigned char *answer, int length, char hosts[][MAIL_DNS_NAME_MAX], int max)
{
	unsigned prefs[64];
	const unsigned char *end = answer + length;
	const unsigned char *p;
	char name[MAIL_DNS_NAME_MAX];
	unsigned questions, answers, i;
	int n, count = 0;

	if (answer == NULL || length < DNS_HEADER || max <= 0) {
		return -1;
	}
	if (max > 64) {
		max = 64;
	}
	questions = get16(answer + 4);
	answers = get16(answer + 6);
	p = answer + DNS_HEADER;
	for (i = 0; i < questions; i++) {
		n = dn_expand(answer, end, p, name, sizeof(name));
		if (n < 0 || p + n + 4 > end) {
			return -1;
		}
		p += n + 4;
	}
	for (i = 0; i < answers; i++) {
		unsigned type, class, rdlength;
		n = dn_expand(answer, end, p, name, sizeof(name));
		if (n < 0 || p + n + 10 > end) {
			return -1;
		}
		p += n;
		type = get16(p);
		class = get16(p + 2);
		rdlength = get16(p + 8);
		p += 10;
		if (p + rdlength > end) {
			return -1;
		}
		/* CNAMEs and other records before the MX are passed over */
		if (type == DNS_TYPE_MX && class == DNS_CLASS_IN && rdlength > 2 && count < max) {
			unsigned pref = get16(p);
			int j;
			if (dn_expand(answer, end, p + 2, name, sizeof(name)) < 0) {
				return -1;
			}
			/* kept in order of preference, lowest first */
			for (j = count; j > 0 && prefs[j - 1] > pref; j--) {
				prefs[j] = prefs[j - 1];
				memcpy(hosts[j], hosts[j - 1], MAIL_DNS_NAME_MAX);
			}
			prefs[j] = pref;
			strncpy(hosts[j], name, MAIL_DNS_NAME_MAX - 1);
			hosts[j][MAIL_DNS_NAME_MAX - 1] = '\0';
			count++;
		}
		p += rdlength;
	}
	return count;
}

int
mail_dns_lookup_mx(const char *domain, char hosts[][MAIL_DNS_NAME_MAX], int max)
{
	unsigned char answer[4096];
	int length;

	if (domain == NULL || *domain == '\0') {
		return -1;
	}
	length = res_query(domain, DNS_CLASS_IN, DNS_TYPE_MX, answer, sizeof(answer));
	if (length < 0) {
		return -1;
	}
	if (length > (int)sizeof(answer)) {
		length = sizeof(answer);
	}
	return mail_dns_parse_mx(answer, length, hosts, max);
}

int
mail_dns_parse_srv(const unsigned char *answer, int length, struct mail_dns_srv *records, int max)
{
	const unsigned char *end = answer + length;
	const unsigned char *p;
	char name[MAIL_DNS_NAME_MAX];
	unsigned questions, answers, i;
	int n, count = 0;

	if (answer == NULL || length < DNS_HEADER || max <= 0) {
		return -1;
	}
	questions = get16(answer + 4);
	answers = get16(answer + 6);
	p = answer + DNS_HEADER;
	for (i = 0; i < questions; i++) {
		n = dn_expand(answer, end, p, name, sizeof(name));
		if (n < 0 || p + n + 4 > end) {
			return -1;
		}
		p += n + 4;
	}
	for (i = 0; i < answers; i++) {
		unsigned type, class, rdlength;
		n = dn_expand(answer, end, p, name, sizeof(name));
		if (n < 0 || p + n + 10 > end) {
			return -1;
		}
		p += n;
		type = get16(p);
		class = get16(p + 2);
		rdlength = get16(p + 8);
		p += 10;
		if (p + rdlength > end) {
			return -1;
		}
		if (type == DNS_TYPE_SRV && class == DNS_CLASS_IN && rdlength > 6 && count < max) {
			struct mail_dns_srv r;
			int j;
			r.priority = get16(p);
			r.port = get16(p + 4);
			if (dn_expand(answer, end, p + 6, r.target, sizeof(r.target)) < 0) {
				return -1;
			}
			for (j = count; j > 0 && records[j - 1].priority > r.priority; j--) {
				records[j] = records[j - 1];
			}
			records[j] = r;
			count++;
		}
		p += rdlength;
	}
	return count;
}

int
mail_dns_lookup_srv(const char *name, struct mail_dns_srv *records, int max)
{
	unsigned char answer[4096];
	int length;

	if (name == NULL || *name == '\0') {
		return -1;
	}
	length = res_query(name, DNS_CLASS_IN, DNS_TYPE_SRV, answer, sizeof(answer));
	if (length < 0) {
		return -1;
	}
	if (length > (int)sizeof(answer)) {
		length = sizeof(answer);
	}
	return mail_dns_parse_srv(answer, length, records, max);
}
