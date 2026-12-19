/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The password check of dschkpwd, apart from its main() so the tests can
 * run it against fixture directories.
 */

#ifndef DS_CHKPWD_H
#define DS_CHKPWD_H

#include <sys/types.h>

/* dschkpwd's exit status, which SudoAskPass reads. */
enum dschk_result {
	DSCHK_ACCEPTED = 0,
	DSCHK_REJECTED = 1,	/* wrong password, or none set: locked */
	DSCHK_NOT_DIRECTORY = 2, /* the account is not a directory user */
	DSCHK_UNAVAILABLE = 3	/* the database cannot be read */
};

/*
 * Check `password` for the directory user with `uid`. The hash is looked
 * up while the caller still has root, then `drop` (may be NULL) is called
 * before the slow crypt(3), so the comparison runs unprivileged.
 */
enum dschk_result	dschk_verify(uid_t uid, const char *password,
			    int (*drop)(void));

#endif /* DS_CHKPWD_H */
