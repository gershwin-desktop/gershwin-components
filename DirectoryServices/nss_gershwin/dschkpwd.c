/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * dschkpwd: checks the password of the directory user who runs it, read
 * from standard input, and answers with its exit status (chkpwd.h).
 * Installed setuid root, because the hashes are readable by root only and
 * SudoAskPass, which runs as the user, wants to tell a mistyped password
 * before handing it to sudo. Like Linux-PAM's unix_chkpwd it takes no
 * account name: it can only ever check the caller's own password, and it
 * waits after a wrong one so it is no faster an oracle than sudo itself.
 */

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "chkpwd.h"

#define DSCHK_MAX_PASSWORD	1024
#define DSCHK_FAIL_DELAY	2	/* seconds */

static int
drop_privileges(void)
{
	if (setgid(getgid()) == -1 || setuid(getuid()) == -1)
		return (-1);
	/* A setuid that left root reachable again would be no drop at all. */
	if (getuid() != 0 && setuid(0) != -1)
		return (-1);
	return (0);
}

int
main(int argc, char *argv[])
{
	char password[DSCHK_MAX_PASSWORD + 2];
	size_t len;
	enum dschk_result r;

	(void)argv;
	if (argc != 1 || isatty(STDIN_FILENO)) {
		fprintf(stderr, "dschkpwd: checks the password on standard input "
		    "for the calling directory user; meant for SudoAskPass\n");
		return (DSCHK_UNAVAILABLE);
	}
	if (geteuid() != 0) {
		fprintf(stderr, "dschkpwd: not installed setuid root\n");
		return (DSCHK_UNAVAILABLE);
	}

	if (fgets(password, sizeof(password), stdin) == NULL)
		password[0] = '\0';
	len = strlen(password);
	if (len > 0 && password[len - 1] == '\n')
		password[--len] = '\0';
	if (len > DSCHK_MAX_PASSWORD) {
		explicit_bzero(password, sizeof(password));
		return (DSCHK_REJECTED);
	}

	r = dschk_verify(getuid(), password, drop_privileges);
	explicit_bzero(password, sizeof(password));
	if (r == DSCHK_REJECTED)
		sleep(DSCHK_FAIL_DELAY);
	return (r);
}
