/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the helper writes down for each item of a menu, and how much of it at
   most; the launcher reads it with the same numbers. */

/* A menu beyond these is not shown in the menu bar at all, rather than cut. */
#define MENU_MAX_ITEMS 4096
#define MENU_MAX_DEPTH 8
#define MENU_MAX_TITLE 512
#define MENU_ANSWER_BYTES (512 * 1024)

enum MenuItemFlag {
    ITEM_SEPARATOR = 1,
    ITEM_DISABLED = 2,
    ITEM_CHECKED = 4,
    ITEM_RADIO = 8,
    ITEM_SUBMENU = 16,
    /* The words come from a drawing: an ampersand in them is one. */
    ITEM_DRAWN = 32
};
