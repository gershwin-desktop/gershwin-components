/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/*
 * Starting the window manager before the rest of the session.
 *
 * The GNUstep X11 backend asks once, when an app connects to the display,
 * whether a window manager runs (_NET_SUPPORTING_WM_CHECK on the root
 * window, naming a window that names itself).  An app that connects
 * before the window manager has set that up spends its whole life without
 * the window manager's hints: wrong frame extents, so the title bar covers
 * part of its windows, and no window types.  So the supervisor starts the
 * window manager first and waits, briefly, until it is ready.
 */
#ifndef GERSHWIN_SESSION_WM_H
#define GERSHWIN_SESSION_WM_H

/* The index of the window manager among the names (bare names or paths),
 * or -1 when none of them is. */
int GSSessionWindowManagerIndex(char *const names[], int count);

typedef enum {
  GSSessionWMReady = 1,        /* a window manager runs on the display */
  GSSessionWMTimedOut = 0,     /* the display answered, but no window manager */
  GSSessionWMUnreachable = -1, /* the display never answered */
  GSSessionWMGaveUp = -2       /* keepWaiting said to stop */
} GSSessionWMResult;

/* Waits up to timeout seconds until a window manager is ready on the
 * display (NULL for $DISPLAY), looking about every 10 ms.  keepWaiting is
 * asked before each look; when it returns 0 the wait ends, so a window
 * manager that dies, or a session told to end, does not hold things up. */
GSSessionWMResult GSSessionWaitForWindowManager(const char *display, double timeout,
                                                int (*keepWaiting)(void *ctx), void *ctx);

#endif
