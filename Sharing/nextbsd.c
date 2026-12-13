/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#include "nextbsd.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

int nextbsd_is_sysname(const char *sysname)
{
    return sysname != NULL && strcmp(sysname, "NextBSD") == 0;
}

/* Length of s without trailing whitespace. */
static size_t trimmed_length(const char *s)
{
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) {
        len--;
    }
    return len;
}

computer_name_result computer_name_parse_scutil_get(const char *key,
                                                    const char *output,
                                                    int exit_status,
                                                    char *name,
                                                    size_t size)
{
    size_t len = trimmed_length(output);

    if (size > 0) {
        name[0] = '\0';
    }

    if (exit_status != 0) {
        /* scutil fails with "<key>: not set" for a name nobody chose, which
         * is a valid state and not an error. */
        char not_set[128];
        int n = snprintf(not_set, sizeof(not_set), "%s: not set", key);
        if (n > 0 && (size_t)n == len && strncmp(output, not_set, len) == 0) {
            return COMPUTER_NAME_NOT_SET;
        }
        return COMPUTER_NAME_ERROR;
    }

    if (len == 0 || len >= size || strchr(output, ':') != NULL) {
        return COMPUTER_NAME_ERROR;
    }
    memcpy(name, output, len);
    name[len] = '\0';
    return COMPUTER_NAME_SET;
}

