/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_QT_PRIVATE_H
#define GAD_QT_PRIVATE_H

#include <stdio.h>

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

/* Native file dialogs: the platform theme Qt picked is given a file dialog
   helper that asks the desktop's file panel service. */
void gad_qt_dialogs_start(unsigned (*idle_add)(int (*)(void *), void *));

#endif
