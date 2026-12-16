/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>
#include <sys/types.h>

/* One Menu per display (Q428): each Menu owns the manager selection
 * _MENU_S<screen> with a small window that carries its pid.  A Menu that
 * starts ends the owner when it runs the same program, then owns the
 * selection; a Menu that loses the selection to another one quits (the
 * ICCCM rule), so two bars never stay even when the other Menu does not
 * end this one.  During the A/B period Menu and MenuNext count as the
 * same program (PLAN "Phase 1 result"). */

/* The path a procfs executable link names: Linux appends " (deleted)"
   once the binary was replaced by an update, and the running copy is
   still this program. */
NSString *MBTakeoverPathFromLink(NSString *link);

/* The canonical path of the program process pid runs; nil when it cannot
   be read (gone, a zombie, another user's, no procfs). */
NSString *MBTakeoverExecutableOfProcess(pid_t pid);

/* Whether two executables are the same program: the same file, or Menu
   and MenuNext, each in its bundle (Menu.app/Menu, MenuNext.app/MenuNext),
   wherever installed or built. */
BOOL MBTakeoverSameProgram(NSString *path, NSString *other);

/* The process a starting Menu ends, or 0: the selection owner's pid when
   it is another process that runs the same program.  The pid comes from
   the X server, so nothing else is ever signalled. */
pid_t MBTakeoverVictim(pid_t ownerPID, pid_t ownPID, NSString *ownExecutable,
                       NSString *(^executableOf)(pid_t pid));

/* In main, before the application: ends the Menu that serves $DISPLAY
   (TERM, then KILL after 5 s) and takes the selection on a connection of
   its own.  NO when the display cannot be opened. */
BOOL MBTakeOverDisplay(void);

/* On the X thread: moves the selection to the X thread's connection and
   closes the one MBTakeOverDisplay opened.  NO when another Menu took the
   selection in between: this one is to quit. */
BOOL MBTakeoverMoveTo(Display *display);

/* Whether event tells that another Menu took the selection. */
BOOL MBTakeoverLost(const XEvent *event);
