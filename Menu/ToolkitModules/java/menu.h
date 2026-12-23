/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the values of Swing mean, without any call into Java, so that it can be
 * tested without one. */

#ifndef GAD_JAVA_MENU_H
#define GAD_JAVA_MENU_H

#include <stddef.h>
#include <stdint.h>
#include "gad.h"

/* The text of an item as UTF-8, to be freed.  Swing shows text that starts
   with <html> formatted; the tags are left out then. */
char *gad_java_title(const uint16_t *text, size_t length);

/* A KeyStroke as GDK accelerator; key_char counts when key_code is 0.
   Returns 0 for a key that Menu.app cannot show. */
int gad_java_accel(int key_code, int key_char, int modifiers, unsigned *keyval, unsigned *gdk_mods);

/* The same for a shortcut that is only text, as GTK writes it ("Ctrl+O") or
   with the letters jEdit uses ("C+o"). */
int gad_java_accel_text(const char *text, unsigned *keyval, unsigned *gdk_mods);

/* Stores the key and says who acts on it.  Swing keeps reacting to all of
   them, so Menu.app only adds the Command key for Control. */
void gad_java_set_accel(GadNode *node, unsigned keyval, unsigned gdk_mods);

/* Menu.app grabs Alt together with the key for each Control shortcut.  Where
   another item has that Alt shortcut, the grab would take it away. */
void gad_java_keep_alt_keys(GadNode *root);

#endif
