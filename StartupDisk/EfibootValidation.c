/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "EfibootValidation.h"

#include <ctype.h>
#include <string.h>

/* Counts the hex digits at the start of text. */
static size_t hex_prefix_length(const char *text)
{
    size_t n = 0;
    while (text[n] != '\0' && isxdigit((unsigned char)text[n])) {
        n++;
    }
    return n;
}

int efiboot_is_boot_number(const char *text)
{
    size_t n;
    if (text == NULL) {
        return 0;
    }
    n = hex_prefix_length(text);
    return n >= 1 && n <= 4 && text[n] == '\0';
}

int efiboot_is_boot_order(const char *text)
{
    size_t entries = 0;
    if (text == NULL || *text == '\0') {
        return 0;
    }
    for (;;) {
        size_t n = hex_prefix_length(text);
        if (n < 1 || n > 4) {
            return 0;
        }
        entries++;
        if (entries > EFIBOOT_MAX_ORDER_ENTRIES) {
            return 0;
        }
        text += n;
        if (*text == '\0') {
            return 1;
        }
        if (*text != ',') {
            return 0;
        }
        text++;
    }
}
