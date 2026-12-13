/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#include <stddef.h>
#include <sys/types.h>

/*
 * The console session record NextBSD's SettingsHelper reads. SettingsHelper
 * makes the root-only settings changes (the sound output and input, the
 * time zone, the accounts, ...) only for processes in the console session,
 * and it learns that session from the newest /var/run/loginwindow/<uid>.session
 * (nextbsd-userland src/SettingsHelper/sh_session.c):
 *
 *	boot <kern.boot_id in hex>
 *	user <name>
 *	uid <uid>
 *	sid <the session leader's pid, which is the session id>
 *	pid <pid> <its start, microseconds since boot>
 *
 * A process counts as in the session when it is in the leader's Unix
 * session or descends from a process that is. Only the leader is listed:
 * listing every process of the user would let one started over ssh pass
 * as the console's. The folder and the file must be root's, writable by
 * nobody else, or SettingsHelper ignores them.
 */

/* where NextBSD's SettingsHelper looks */
extern const char *const LWConsoleSessionDirectory;

/* The record's text into buf. Returns its length, or -1 when it does not
   fit or the user name is not one word (SettingsHelper reads it with %s). */
int LWConsoleSessionFormat(char *buf, size_t size, const char *bootID,
                           const char *user, unsigned long uid, long sid,
                           long long leaderStart);

/* Write dir/<uid>.session for the session led by leader, making dir if
   needed. Returns 0, or -1 with errno; ENOTSUP where the system has no
   boot identity or process start times to name the session by (only the
   BSDs have them, and only NextBSD has SettingsHelper). */
int LWConsoleSessionWrite(const char *dir, const char *user, uid_t uid,
                          pid_t leader);

/* Remove dir/<uid>.session. Returns 0 (also when there is none), or -1
   with errno. */
int LWConsoleSessionRemove(const char *dir, uid_t uid);
