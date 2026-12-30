/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* network-helper on OpenBSD and NetBSD, with nothing but their base system:
 * OpenBSD's ifconfig joins WPA networks itself and dhcpleased gets the
 * address; on NetBSD wpa_supplicant and dhcpcd do. */

#ifndef NETWORK_HELPER_BSD_H
#define NETWORK_HELPER_BSD_H

/* Runs argv[1] with its arguments; the exit status. */
int native_bsd_command(int argc, char *argv[]);

#endif
