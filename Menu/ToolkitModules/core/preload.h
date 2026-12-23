/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the libraries loaded with LD_PRELOAD have in common.  They export
 * nothing and need only the C library, so this is linked into each of them. */

#ifndef GAD_PRELOAD_H
#define GAD_PRELOAD_H

/* Runs fn on a detached thread that takes none of the program's signals. */
void gad_preload_thread(void *(*fn)(void *));

/* Loads the library core, which is next to the calling one, and returns its
   function symbol, or NULL with a message. */
void *gad_preload_core(const char *core, const char *symbol);

#endif
