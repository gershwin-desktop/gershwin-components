/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_TK_MENU_H
#define GAD_TK_MENU_H

#include "gad.h"

/* What tk.c's scripts and the parser agree on: records of fields, with
 * separators that are taken out of the texts themselves.
 *   I menu index label accelerator enabled state   an item
 *   M menu index label enabled                     a submenu, its items follow
 *   E                                              the end of a submenu
 *   S                                              a separator
 *   D                                              a menu filled on use
 *   K sequence                                     a binding of the focused widget */
#define GAD_TK_FIELD '\x1f'
#define GAD_TK_RECORD '\x1e'

/* What a node's widget pointer is. */
typedef struct
{
  void *interp;
  int index;
  char menu[];
} GadTkTarget;

GadNode *gad_tk_tree(const char *records, void *interp, int *dynamic);

/* Reads the accelerator texts Tk programs write ("Ctrl+O", "Ctrl-Shift-S",
   "^Q", "<Control-Key-o>", "Alt+F4", "Page Up").  Returns 0 for anything that
   is no single key ("Double-Click", "C-x C-s"). */
int gad_tk_accel(const char *text, unsigned *keyval, unsigned *gdk_mods);

/* Whether a Tk binding such as <Alt-Key-c> reacts to Alt with this key. */
int gad_tk_binding_takes(const char *sequence, unsigned keyval, int shift);

#endif
