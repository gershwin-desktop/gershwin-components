/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <sys/types.h>

/* Whether a process still runs.  A process that has ended but was not yet
   reaped by its parent (a zombie) has ended: its windows and its menus are
   gone, and kill(pid, 0) alone would still call it alive.  A process of
   another user that runs is alive. */
BOOL MenuProcessIsAlive(pid_t pid);

/* The state letter of a Linux /proc/<pid>/stat line ("1234 (name) S ..."),
   read after the last ")" since the name may hold spaces and parentheses;
   0 when the line does not have one. */
char MenuProcStatState(NSString *statLine);
