/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "NetworkHelperValidation.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

int nh_is_interface_name(const char *name)
{
    size_t n;
    if (name == NULL || name[0] == '\0' || name[0] == '-') {
        return 0;
    }
    for (n = 0; name[n] != '\0'; n++) {
        unsigned char c = (unsigned char)name[n];
        if (n >= 15) {
            return 0;
        }
        if (!isalnum(c) && c != '_' && c != '.' && c != ':' && c != '-') {
            return 0;
        }
    }
    return 1;
}

int nh_ssid_hex(const char *ssid, char *out, size_t out_size)
{
    static const char digits[] = "0123456789abcdef";
    size_t len;
    size_t i;
    if (ssid == NULL || out == NULL) {
        return 0;
    }
    len = strlen(ssid);
    if (len < 1 || len > 32 || out_size < len * 2 + 1) {
        return 0;
    }
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)ssid[i];
        out[2 * i] = digits[c >> 4];
        out[2 * i + 1] = digits[c & 0x0f];
    }
    out[2 * len] = '\0';
    return 1;
}

int nh_psk_argument(const char *password, char *out, size_t out_size)
{
    size_t len;
    size_t i;
    int all_hex = 1;
    if (password == NULL || out == NULL) {
        return 0;
    }
    len = strlen(password);
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)password[i];
        if (c < 0x20 || c > 0x7e) {
            return 0;
        }
        if (!isxdigit(c)) {
            all_hex = 0;
        }
    }
    if (len == 64 && all_hex) {
        if (out_size < len + 1) {
            return 0;
        }
        memcpy(out, password, len + 1);
        return 1;
    }
    if (len < 8 || len > 63 || out_size < len + 3) {
        return 0;
    }
    snprintf(out, out_size, "\"%s\"", password);
    return 1;
}
