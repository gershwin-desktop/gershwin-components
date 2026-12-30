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

/* The process that a window's _NET_WM_PID names, or 0 when the number cannot
   be its process.  A program in a container (Flatpak) writes the number it
   has in there, small ones that nearly every sandboxed program shares: here
   they name kernel threads and system services.  Taken at its word, two such
   programs count as one, and Force Quit ends somebody else.  A program with a
   window that belongs to this user has an executable this user can read. */
pid_t MenuProcessNamedByWindow(pid_t pid);

/* Whether pid is program itself or a process it started, directly or
   through another: a program may leave its menus to a helper it runs. */
BOOL MenuProcessBelongsTo(pid_t pid, pid_t program);

/* The state letter of a Linux /proc/<pid>/stat line ("1234 (name) S ..."),
   read after the last ")" since the name may hold spaces and parentheses;
   0 when the line does not have one. */
char MenuProcStatState(NSString *statLine);
