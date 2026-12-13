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
 * A process counts as in the session when it or one of its ancestors is
 * in the leader's Unix session or listed. Listed are the leader and the
 * user's own launchd, which starts the desktop's apps (gershwin-session
 * hands them to it), so they descend from it, not from the leader.
 * Listing every process of the user instead would let one started over
 * ssh pass as the console's. The folder and the file must be root's,
 * writable by nobody else, or SettingsHelper ignores them.
 */

/* where NextBSD's SettingsHelper looks */
extern const char *const LWConsoleSessionDirectory;

/* a member listed besides the leader, with its start (microseconds
   since boot), by which SettingsHelper tells it from a later process
   that got the same pid */
typedef struct
{
    pid_t pid;
    long long start;
} LWConsoleSessionMember;

/* The record's text into buf. Returns its length, or -1 when it does not
   fit or the user name is not one word (SettingsHelper reads it with %s). */
int LWConsoleSessionFormat(char *buf, size_t size, const char *bootID,
                           const char *user, unsigned long uid, long sid,
                           long long leaderStart,
                           const LWConsoleSessionMember *members,
                           size_t count);

/* Write dir/<uid>.session for the session led by leader, listing the
   count processes in members too, making dir if needed. Returns 0, or -1
   with errno (ESRCH when the leader or a member is not running); ENOTSUP
   where the system has no boot identity or process start times to name
   the session by (only the BSDs have them, and only NextBSD has
   SettingsHelper). */
int LWConsoleSessionWrite(const char *dir, const char *user, uid_t uid,
                          pid_t leader, const pid_t *members, size_t count);

/* The user's own launchd (a /sbin/launchd of that user, started by the
   system's launchd), or 0 when there is none or the system has none. */
pid_t LWConsoleSessionUserLaunchd(uid_t uid);

/* Remove dir/<uid>.session. Returns 0 (also when there is none), or -1
   with errno. */
int LWConsoleSessionRemove(const char *dir, uid_t uid);
