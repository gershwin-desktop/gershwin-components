/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 *
 * Plain C without GNUstep so that the privileged sharing-helper can use it.
 */

#ifndef SHARING_NEXTBSD_H
#define SHARING_NEXTBSD_H

#include <stddef.h>

#define COMPUTER_NAME_SCUTIL "/usr/sbin/scutil"

typedef enum {
    COMPUTER_NAME_ERROR = -1,
    COMPUTER_NAME_SET = 0,
    COMPUTER_NAME_NOT_SET = 1
} computer_name_result;

/* NextBSD has no rc.conf: launchd runs the daemons and hostnamed picks the
 * hostname at every boot from the configd preferences, so it needs its own
 * paths for everything the FreeBSD code does through rc.conf. */
int nextbsd_is_sysname(const char *sysname);

/* Interprets "scutil --get <key>" given its combined stdout/stderr and exit
 * status.  On COMPUTER_NAME_SET the name is copied into name; it is never
 * truncated. */
computer_name_result computer_name_parse_scutil_get(const char *key,
                                                    const char *output,
                                                    int exit_status,
                                                    char *name,
                                                    size_t size);

#define NEXTBSD_MDNS_PREFS_DIR "/Local/Library/Preferences/mDNSResponder"
#define NEXTBSD_SERVICES_DIR NEXTBSD_MDNS_PREFS_DIR "/Services"

/* mDNSResponder advertises every plist in NEXTBSD_SERVICES_DIR for as long as
 * the file exists, across reboots and without a process of ours.  Writes such
 * a file for one service; returns 0, or -1 when an argument is out of range
 * or the result does not fit (it is never truncated).  The file has no Name,
 * so the service is announced under the computer's name and follows a rename
 * from anywhere; a stored one would go stale. */
int nextbsd_service_plist(const char *type, int port,
                          char *buf, size_t size);

#endif
