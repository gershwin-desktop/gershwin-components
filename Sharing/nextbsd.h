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

#endif
