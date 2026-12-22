/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTWindowProcess.h"

#include <X11/Xatom.h>
#include <X11/Xlib.h>

/* The window can be gone at any time, which Xlib would end this program for. */
static int ignoreError(Display *display, XErrorEvent *event)
{
    (void)display;
    (void)event;
    return 0;
}

pid_t BTProcessOfWindow(unsigned int xWindow)
{
    /* Menu compares with this very property, so nothing else will do. */
    Display *display = XOpenDisplay(NULL);
    Atom type = None;
    int format = 0;
    unsigned long count = 0;
    unsigned long rest = 0;
    unsigned char *value = NULL;
    pid_t process = 0;
    if (display == NULL) {
        return 0;
    }
    XSetErrorHandler(ignoreError);
    if (XGetWindowProperty(display, xWindow, XInternAtom(display, "_NET_WM_PID", False), 0, 1, False,
                           XA_CARDINAL, &type, &format, &count, &rest, &value) == Success
        && type == XA_CARDINAL && format == 32 && count == 1) {
        process = (pid_t)*(unsigned long *)(void *)value;
    }
    if (value != NULL) {
        XFree(value);
    }
    XCloseDisplay(display);
    return process;
}
