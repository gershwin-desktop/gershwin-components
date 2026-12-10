/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What network-helper accepts before it hands text to programs it runs as
 * root.  Plain C, like the helper. */

#ifndef NETWORK_HELPER_VALIDATION_H
#define NETWORK_HELPER_VALIDATION_H

#include <stddef.h>

/* An interface name such as eth0, wlan0 or enp0s31f6: 1 to 15 letters,
 * digits, '_', '.', ':' or '-', not starting with '-'. */
int nh_is_interface_name(const char *name);

/* Writes an SSID of 1 to 32 bytes as the hex form wpa_supplicant takes
 * unquoted, so no byte of a broadcast name is ever parsed.  Returns 0 if
 * the SSID is empty, too long or out does not fit it. */
int nh_ssid_hex(const char *ssid, char *out, size_t out_size);

/* Writes the psk value for wpa_cli: a passphrase of 8 to 63 printable
 * ASCII characters in double quotes, or a 64 digit hex key as it is.
 * Returns 0 for anything else. */
int nh_psk_argument(const char *password, char *out, size_t out_size);

#endif
