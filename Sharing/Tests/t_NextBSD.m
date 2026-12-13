/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* NextBSD keeps the computer name in configd preferences, so the helper must
 * read it through "scutil --get" and tell "not set" apart from a failure;
 * reading a failure as a name would put an error text into the pane. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "nextbsd.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char name[64];

    PASS(nextbsd_is_sysname("NextBSD"), "NextBSD names the computer through scutil");
    PASS(!nextbsd_is_sysname("FreeBSD"), "FreeBSD keeps its rc.conf path");
    PASS(!nextbsd_is_sysname("Linux"), "Linux keeps its /etc/hostname path");
    PASS(!nextbsd_is_sysname("OpenBSD"), "OpenBSD keeps its /etc/myname path");
    PASS(!nextbsd_is_sysname("nextbsd"), "the sysname match is exact");

    strcpy(name, "stale");
    PASS(computer_name_parse_scutil_get("ComputerName", "pi500\n", 0, name, sizeof(name)) == COMPUTER_NAME_SET
         && strcmp(name, "pi500") == 0,
         "a set name is returned without its newline");

    strcpy(name, "stale");
    PASS(computer_name_parse_scutil_get("ComputerName", "ComputerName: not set\n", 1, name, sizeof(name)) == COMPUTER_NAME_NOT_SET
         && name[0] == '\0',
         "\"not set\" with a failing status means no name was chosen");

    PASS(computer_name_parse_scutil_get("ComputerName", "HostName: not set\n", 1, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "\"not set\" for another key is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "SCPreferencesCreate() failed\n", 1, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "any other failure is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "ComputerName: not set\n", 0, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "\"not set\" with a success status is not trusted");

    PASS(computer_name_parse_scutil_get("ComputerName", "\n", 0, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "an empty name on success is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "a very long computer name\n", 0, name, 8) == COMPUTER_NAME_ERROR,
         "a name that does not fit is an error, not truncated");

    [pool release];
    return 0;
}
