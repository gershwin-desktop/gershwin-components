/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_GTK_TRAY_H
#define GAD_GTK_TRAY_H

#include "gad.h"

/* Watches the appindicator icons the program makes; fill appends the items of
   a GtkMenu to parent.  Does nothing in a program without appindicator. */
void gad_tray_init(void (*fill)(GadNode *parent, void *menu));

#endif
