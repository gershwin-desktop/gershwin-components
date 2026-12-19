/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * dschkpwd's check against fixture directories: the caller's own account
 * only, noPassword, a locked account, the hash taken from Passwords.plist
 * and never from Users.plist, and privileges dropped before crypt(3).
 */

#if defined(__linux__)
#include <crypt.h>
#endif
#include <sys/stat.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "chkpwd.h"
#include "dsdb.h"

static int failures;
static int checks;

#define CHECK(cond) do {						\
	checks++;							\
	if (!(cond)) {							\
		failures++;						\
		fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
	}								\
} while (0)

static char local[300], network[300];
static int drops;

static void
write_file(const char *dir, const char *name, const char *text)
{
	char path[600];
	FILE *fp;

	snprintf(path, sizeof(path), "%s/%s", dir, name);
	fp = fopen(path, "w");
	if (fp == NULL) {
		perror(path);
		exit(2);
	}
	fputs(text, fp);
	fclose(fp);
}

static int
count_drop(void)
{
	drops++;
	return (0);
}

static int
failing_drop(void)
{
	return (-1);
}

static const char users[] =
"<plist><dict>\n"
"<key>jane</key><dict><key>uid</key><integer>1001</integer>"
"<key>passwordHash</key><string>%s</string></dict>\n"
"<key>guest</key><dict><key>uid</key><integer>1002</integer>"
"<key>noPassword</key><true/></dict>\n"
"<key>locked</key><dict><key>uid</key><integer>1003</integer></dict>\n"
"</dict></plist>\n";

int
main(void)
{
	char root[] = "/tmp/chkpwd_test.XXXXXX";
	char text[2048], path[600];
	char secret[256], other[256];
	const char *h;

	if (mkdtemp(root) == NULL) {
		perror("mkdtemp");
		return (2);
	}
	snprintf(local, sizeof(local), "%s/Local", root);
	snprintf(network, sizeof(network), "%s/Network", root);
	if (mkdir(local, 0755) == -1 || mkdir(network, 0755) == -1) {
		perror("mkdir");
		return (2);
	}
#ifdef __OpenBSD__
	if (crypt_newhash("secret", "bcrypt,a", secret, sizeof(secret)) == -1 ||
	    crypt_newhash("other", "bcrypt,a", other, sizeof(other)) == -1)
		return (2);
#else
	h = crypt("secret", "$6$saltsalt$");
	if (h == NULL)
		return (2);
	snprintf(secret, sizeof(secret), "%s", h);
	h = crypt("other", "$6$saltsalt$");
	if (h == NULL)
		return (2);
	snprintf(other, sizeof(other), "%s", h);
#endif
	(void)h;
	/* Users.plist still holds an old hash of "other": it must not count. */
	snprintf(text, sizeof(text), users, other);
	write_file(local, DS_USERS_PLIST, text);
	snprintf(text, sizeof(text),
	    "<plist><dict><key>jane</key><string>%s</string></dict></plist>\n",
	    secret);
	write_file(local, DS_PASSWORDS_PLIST, text);
	dsdb_set_dirs(local, network);

	CHECK(dschk_verify(1001, "secret", count_drop) == DSCHK_ACCEPTED);
	CHECK(drops == 1);
	CHECK(dschk_verify(1001, "wrong", count_drop) == DSCHK_REJECTED);
	CHECK(dschk_verify(1001, "other", count_drop) == DSCHK_REJECTED);
	CHECK(dschk_verify(1001, "", count_drop) == DSCHK_REJECTED);
	CHECK(dschk_verify(1002, "anything", count_drop) == DSCHK_ACCEPTED);
	CHECK(dschk_verify(1003, "", count_drop) == DSCHK_REJECTED);
	CHECK(dschk_verify(4242, "secret", count_drop) == DSCHK_NOT_DIRECTORY);
	/* No verdict without the privilege drop. */
	CHECK(dschk_verify(1001, "secret", failing_drop) == DSCHK_UNAVAILABLE);

	/* Unparsable hashes: no verdict, never "accepted". */
	write_file(local, DS_PASSWORDS_PLIST, "<plist><dict><key>jane</key>");
	CHECK(dschk_verify(1001, "secret", count_drop) == DSCHK_UNAVAILABLE);
	/* No Passwords.plist: nobody has a password. */
	snprintf(path, sizeof(path), "%s/%s", local, DS_PASSWORDS_PLIST);
	(void)unlink(path);
	CHECK(dschk_verify(1001, "secret", count_drop) == DSCHK_REJECTED);
	CHECK(dschk_verify(1002, "", count_drop) == DSCHK_ACCEPTED);
	/* No users database: unavailable. */
	snprintf(path, sizeof(path), "%s/%s", local, DS_USERS_PLIST);
	(void)unlink(path);
	CHECK(dschk_verify(1001, "secret", count_drop) == DSCHK_UNAVAILABLE);

	(void)rmdir(local);
	(void)rmdir(network);
	(void)rmdir(root);
	if (failures) {
		fprintf(stderr, "FAILED: %d checks, %d failures\n", checks, failures);
		return (1);
	}
	printf("OK: %d checks, 0 failures\n", checks);
	return (0);
}
