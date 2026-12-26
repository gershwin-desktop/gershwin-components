/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* JFileChooser shown as the desktop's open and save panels (filechooser.c),
 * and the rules that need no Java (chooserrules.c). */

#ifndef GAD_JAVA_CHOOSER_H
#define GAD_JAVA_CHOOSER_H

#include <stddef.h>
#include <stdint.h>
#include "panelclient.h"
#include "vm.h"

/* JFileChooser's constants, part of its published interface. */
enum { GAD_JAVA_OPEN_DIALOG = 0, GAD_JAVA_SAVE_DIALOG = 1, GAD_JAVA_CUSTOM_DIALOG = 2 };
enum { GAD_JAVA_FILES_ONLY = 0, GAD_JAVA_DIRECTORIES_ONLY = 1, GAD_JAVA_FILES_AND_DIRECTORIES = 2 };

/* UTF-16 of Java and UTF-8, both ways; to be freed.  Pairs that do not match
   and bytes that are no UTF-8 become U+FFFD. */
char *gad_java_utf8(const uint16_t *text, size_t length);
uint16_t *gad_java_utf16(const char *text, size_t *length);

/* GAD_PANEL_OPEN, _SAVE or _FOLDER for getDialogType and getFileSelectionMode. */
int gad_java_panel_mode(int dialog_type, int selection_mode);

/* A FileNameExtensionFilter extension ("txt", ".txt") as pattern "*.txt", to
   be freed; NULL for an empty one. */
char *gad_java_extension_pattern(const char *extension);

/* Starts showing JFileChooser dialogs as panels; idle_add runs a function on
   the event dispatch thread.  Call on a thread attached to Java. */
void gad_java_choosers_start(JavaEnv env, unsigned (*idle_add)(int (*)(void *), void *));

#endif
