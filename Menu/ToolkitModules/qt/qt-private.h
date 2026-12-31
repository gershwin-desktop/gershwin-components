/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_QT_PRIVATE_H
#define GAD_QT_PRIVATE_H

#include <stdio.h>
#include "gad.h"

/* What qt.c (the menu bar) and filedialog.c (the file dialogs) share: the
   symbol lookup and the value types both read. */

extern int gQt6;
extern int gDebug;
#define TRACE(...) do { if (gDebug) fprintf(stderr, "qt-appmenu-do: " __VA_ARGS__); } while (0)

extern void (*p_arrayDeallocate)(void *data, long size, long align);
extern void (*p_listDispose)(void *data);
extern void (*p_fromUtf8Qt5)(void *ret, const char *data, int size);
extern void (*p_fromUtf8Qt6)(void *ret, long size, const char *data);

/* A function or variable of the loaded Qt (or GLib) libraries, by symbol name. */
void *sym(const char *name);
/* Drops one reference of a Qt implicitly shared block; 1 when it was the last. */
int ref_release(int *ref);
void qstring_free(void *qs);
char *qstring_to_utf8(const void *qs, int as_menu_text);

/* What qt.c offers the tray icons (tray.c).  The lists are copies to free(). */
void **gad_qt_top_widgets(int *count);
void **gad_qt_find_children(const void *parent, const void *meta, int *count);
int gad_qt_is_class(const void *object, const char *name);
unsigned long gad_qt_window_id(const void *widget);
void gad_qt_fill_menu(GadNode *parent, const void *menu);
void gad_qt_activate(void *action);
void gad_qt_tray_start(unsigned (*idle_add)(int (*)(void *), void *),
                       unsigned (*timeout_add)(unsigned, int (*)(void *), void *));

/* Native file dialogs: the platform theme Qt picked is given a file dialog
   helper that asks the desktop's file panel service. */
void gad_qt_dialogs_start(unsigned (*idle_add)(int (*)(void *), void *));

#endif
