/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The X windows of this process, for toolkits that do not hand them out.
 *
 * xcb and not Xlib: an error on a window that just closed goes to the
 * connection that caused it, never to the error handler of the program. */

#ifndef GAD_XWINDOWS_H
#define GAD_XWINDOWS_H

#include <xcb/xcb.h>

/* A connection of our own; NULL with a message when there is none.  It and the
   functions below belong to one thread. */
xcb_connection_t *gad_x_connect(xcb_window_t *root);

/* The windows of this process that the window manager manages. */
int gad_x_windows(xcb_window_t *windows, int max);

/* The active window if it is one of this process, else 0. */
xcb_window_t gad_x_active_window(void);

#endif
