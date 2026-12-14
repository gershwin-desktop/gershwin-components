/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/*
 * The LaunchAgents that run the session's apps on NextBSD.
 *
 * Each supervised app has a LaunchAgent in /System/Library/LaunchAgents,
 * labelled io.github.gershwin-desktop.<app>, that keeps it alive and sends
 * its output to ~/Library/Logs/<app>.log.  launchd-842 opens
 * StandardErrorPath as given and expands no "~", so gershwin-session loads
 * a private copy of the plist in which those paths name the user's home.
 */
#ifndef GERSHWIN_SESSION_AGENT_H
#define GERSHWIN_SESSION_AGENT_H

#include <stddef.h>

#define GS_SESSION_AGENT_PREFIX "io.github.gershwin-desktop."

/* Writes the agent label for the app name (a bare name or a path) into buf.
 * Returns 0, or -1 when buf is too small. */
int GSSessionAgentLabel(const char *name, char *buf, size_t size);

/* The plist text with every <string> value that starts with "~/" made to
 * start with home instead (escaped for XML).  A "~" anywhere else, or
 * "~user/", is left alone.  The result is malloc()ed; NULL when out of
 * memory. */
char *GSSessionAgentExpandHome(const char *plist, const char *home);

/* Writes the plist at src, with its "~/" values expanded for home, to dst.
 * Returns 0, or -1 with errno set; on failure no dst is left behind. */
int GSSessionAgentWriteExpandedCopy(const char *src, const char *dst, const char *home);

#endif
