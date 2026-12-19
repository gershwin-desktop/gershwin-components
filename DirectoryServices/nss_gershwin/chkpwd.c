/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#if defined(__linux__)
#include <crypt.h>
#endif
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "chkpwd.h"
#include "dsdb.h"

enum dschk_result
dschk_verify(uid_t uid, const char *password, int (*drop)(void))
{
	const struct ds_user *u;
	const char *stored, *computed;
	char *hash;
	int nopass, ok;

	dsdb_lock();
	if (dsdb_refresh_users() != DSDB_OK) {
		dsdb_unlock();
		return (DSCHK_UNAVAILABLE);
	}
	u = dsdb_user_by_uid(uid);
	if (u == NULL) {
		dsdb_unlock();
		return (DSCHK_NOT_DIRECTORY);
	}
	nopass = u->nopass;
	if (dsdb_refresh_passwords() != DSDB_OK) {
		dsdb_unlock();
		return (DSCHK_UNAVAILABLE);
	}
	stored = dsdb_user_hash(u);
	hash = stored != NULL ? strdup(stored) : NULL;
	dsdb_unlock();
	if (stored != NULL && hash == NULL)
		return (DSCHK_UNAVAILABLE);

	if (drop != NULL && drop() == -1) {
		free(hash);
		return (DSCHK_UNAVAILABLE);
	}
	/* The rules pam_unix applies to what nss_gershwin hands root. */
	if (nopass) {
		free(hash);
		return (DSCHK_ACCEPTED);
	}
	if (hash == NULL)
		return (DSCHK_REJECTED);
	computed = crypt(password, hash);
	ok = computed != NULL && strcmp(computed, hash) == 0;
	free(hash);
	return (ok ? DSCHK_ACCEPTED : DSCHK_REJECTED);
}
