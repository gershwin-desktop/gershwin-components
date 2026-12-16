/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The process-wide X error handler (Q049): errors of the X thread's own
   connection are kept for it to ask after, never handed on; on another
   connection (AppKit's) a vanished window is dropped and anything else
   reaches the handler that was there before.  Private Xvfb. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <X11/Xlib.h>
#import "MBXErrorTrap.h"
#import "MBTestXvfb.h"

static int chainedCount = 0;
static int chainedCode = 0;

static int Previous(Display *display, XErrorEvent *event)
{
    (void)display;
    chainedCount++;
    chainedCode = event->error_code;
    return 0;
}

/* A request that fails with BadWindow. */
static void BadWindowOn(Display *display)
{
    XMapWindow(display, (Window)0x7ffffff);
    XSync(display, False);
}

/* A request that fails with BadAtom. */
static void BadAtomOn(Display *display)
{
    char *name = XGetAtomName(display, (Atom)0x7ffffff);
    if (name != NULL) {
        XFree(name);
    }
    XSync(display, False);
}

int main(void)
{
    pid_t server = MBTestXvfbStart();
    if (server == 0) {
        printf("SKIP: no Xvfb\n");
        return 0;
    }
    @autoreleasepool {
        Display *own = XOpenDisplay(NULL);
        Display *other = XOpenDisplay(NULL);
        XSetErrorHandler(Previous);
        MBXErrorTrapInstall(own);

        START_SET("the X error trap");
        PASS(MBXErrorTrapTake() == 0, "no error yet on the thread's connection");
        BadWindowOn(own);
        PASS(chainedCount == 0, "an error on the thread's own connection is not handed on");
        PASS(MBXErrorTrapTake() == BadWindow, "it is kept for the thread to ask after");
        PASS(MBXErrorTrapTake() == 0, "once");
        BadAtomOn(own);
        PASS(chainedCount == 0 && MBXErrorTrapTake() == BadAtom,
             "any kind of error of its own connection");

        BadWindowOn(other);
        PASS(chainedCount == 0 && MBXErrorTrapTake() == 0,
             "a vanished window on another connection is dropped");
        BadAtomOn(other);
        PASS(chainedCount == 1 && chainedCode == BadAtom,
             "other errors of another connection reach the handler before");
        PASS(MBXErrorTrapTake() == 0, "and are not taken for the thread's");

        MBXErrorTrapInstall(own);
        BadAtomOn(other);
        PASS(chainedCount == 2, "installed again, it still chains the first handler only once");
        END_SET("the X error trap");

        XCloseDisplay(other);
        XCloseDisplay(own);
    }
    MBTestXvfbStop(server);
    return 0;
}
