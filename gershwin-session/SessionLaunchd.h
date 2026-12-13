/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/*
 * Running the session's apps as LaunchAgents of the user's per-user
 * launchd, on NextBSD only (built when GS_SESSION_LAUNCHD is defined).
 *
 * The login goes through pam_launchd, which puts LoginWindow's session
 * into the per-user launchd's Background session.  gershwin-session moves
 * itself on into an "Aqua" session of its own, the graphical session type
 * of launchd-842, and loads the agents there.  Creating the session makes
 * launchd bootstrap it with every Aqua agent installed; ours are Disabled,
 * so that bootstrap leaves them to gershwin-session.  launchd keeps them
 * alive (KeepAlive) and writes their output where their plist says; the
 * session belongs to gershwin-session, so when it exits - at logout, or
 * killed - launchd takes the agents down with it and nothing outlives the
 * login.
 */
#ifndef GERSHWIN_SESSION_LAUNCHD_H
#define GERSHWIN_SESSION_LAUNCHD_H

#include <sys/types.h>

/* Moves this process into the Aqua session of its per-user launchd.
 * Returns 0, or -1 when launchd refused. */
int GSSessionLaunchdEnterAquaSession(void);

/* Hands envp ("NAME=value" entries) to the per-user launchd, so the jobs
 * it starts from now on see the session's environment.  Returns 0, or -1
 * with errno set. */
int GSSessionLaunchdSetUserEnvironment(char *const envp[]);

/* Loads the agent plist at path into this session with launchctl, even
 * though it is Disabled (see LaunchAgents/LaunchAgent.plist.in).  Returns 0
 * when launchctl ran and exited 0, else -1. */
int GSSessionLaunchdLoad(const char *path);

/* The pid of the job with this label: > 0 while it runs, 0 while it is
 * loaded but not running, -1 when launchd has no such job. */
pid_t GSSessionLaunchdJobPID(const char *label);

/* Removes the job with this label; launchd stops it.  Returns 0, or -1
 * with errno set. */
int GSSessionLaunchdRemove(const char *label);

#endif
