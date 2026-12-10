/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the efiboot helper accepts from the pane before it runs anything
 * as root.  Plain C so the helper needs no Foundation. */

#ifndef EFIBOOT_VALIDATION_H
#define EFIBOOT_VALIDATION_H

/* A boot entry number as efibootmgr prints it: 1 to 4 hex digits. */
int efiboot_is_boot_number(const char *text);

/* A boot order: boot numbers separated by single commas, at most
 * EFIBOOT_MAX_ORDER_ENTRIES of them, nothing else. */
#define EFIBOOT_MAX_ORDER_ENTRIES 128
int efiboot_is_boot_order(const char *text);

#endif
