/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The file dialogs of GTK 2, 3 and 4, answered by the desktop's open and save
 * panels (core/panelclient.h).  Shared by the GTK 2/3 module and the GTK 4
 * core. */

#ifndef GAD_CHOOSER_H
#define GAD_CHOOSER_H

/* Takes over the file dialogs of the GTK that is loaded; call on the main
   thread once GTK is initialised.  Returns 0 when that GTK lacks something. */
int gad_chooser_init(void);

/* Pure helpers, unit tested without GTK. */

/* Which panel a GtkFileSelection (GTK 2) asks for, which does not say: a
   proposed name or a title that speaks of saving means Save. */
int gad_selection_is_save(const char *title, const char *proposed_name);
/* Whether the paths GTK reports are the ones the panel chose, in any order. */
int gad_same_paths(char *const *a, int na, char *const *b, int nb);

#endif
