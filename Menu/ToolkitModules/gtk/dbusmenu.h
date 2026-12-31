/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_DBUSMENU_H
#define GAD_DBUSMENU_H

#include "gad.h"

/* Calls found(root) on the main thread for every menu bar the program keeps as
   a libdbusmenu tree, as Firefox and Thunderbird do.  Does nothing where
   libdbusmenu is not installed. */
void gad_dbusmenu_init(void (*found)(void *root));

/* Appends the items below root to parent.  changed(data) is called whenever an
   item met here changes later.  *dynamic is the number of submenus the program
   fills when they are opened. */
void gad_dbusmenu_fill(GadNode *parent, void *root, int mode, int *dynamic,
                       void (*changed)(void *data), void *data);

void gad_dbusmenu_activate(void *item);

#endif
