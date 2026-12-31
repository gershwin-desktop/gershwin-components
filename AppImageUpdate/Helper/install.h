/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef INSTALL_H
#define INSTALL_H

/* Puts the file that arrives on standard input into a folder only root can
   change. See install.cpp for what it reads and prints. */
int install(const char *directory, const char *name, const char *previous, long long length,
            unsigned int mode);

#endif
