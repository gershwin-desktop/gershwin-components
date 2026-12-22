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

static pid_t processOfWindow(Display *display, Window window)
{
    /* Menu compares with this very property, so nothing else will do. */
    Atom type = None;
    int format = 0;
    unsigned long count = 0;
    unsigned long rest = 0;
    unsigned char *value = NULL;
    pid_t process = 0;
    if (XGetWindowProperty(display, window, XInternAtom(display, "_NET_WM_PID", False), 0, 1, False,
                           XA_CARDINAL, &type, &format, &count, &rest, &value) == Success
        && type == XA_CARDINAL && format == 32 && count == 1) {
        process = (pid_t)*(unsigned long *)(void *)value;
    }
    if (value != NULL) {
        XFree(value);
    }
    return process;
}

pid_t BTProcessOfWindow(unsigned int xWindow)
{
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        return 0;
    }
    XSetErrorHandler(ignoreError);
    pid_t process = processOfWindow(display, xWindow);
    XCloseDisplay(display);
    return process;
}

/* A window manager puts windows into frames of its own. */
static void addProcesses(Display *display, Window window, int depth, NSMutableSet *processes)
{
    Window root = None;
    Window parent = None;
    Window *children = NULL;
    unsigned int count = 0;
    if (XQueryTree(display, window, &root, &parent, &children, &count) == 0) {
        return;
    }
    for (unsigned int i = 0; i < count; i++) {
        XWindowAttributes attributes;
        /* Wine keeps windows of one point for itself. */
        if (XGetWindowAttributes(display, children[i], &attributes) == 0 || attributes.map_state != IsViewable
            || attributes.width < 10 || attributes.height < 10) {
            continue;
        }
        pid_t process = processOfWindow(display, children[i]);
        if (process != 0) {
            [processes addObject:@(process)];
        } else if (depth > 1) {
            addProcesses(display, children[i], depth - 1, processes);
        }
    }
    if (children != NULL) {
        XFree(children);
    }
}

NSSet *BTProcessesWithWindows(void)
{
    NSMutableSet *processes = [NSMutableSet set];
    Display *display = XOpenDisplay(NULL);
    if (display != NULL) {
        XSetErrorHandler(ignoreError);
        addProcesses(display, DefaultRootWindow(display), 3, processes);
        XCloseDisplay(display);
    }
    return processes;
}
