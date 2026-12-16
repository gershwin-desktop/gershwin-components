/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "MBXErrorTrap.h"
#include <stdatomic.h>

/* Set before the X thread starts, read from every thread afterwards. */
static XErrorHandler chained = NULL;
static Display *ownDisplay = NULL;
static atomic_int lastOwnError = 0;

static int MBXErrorTrapHandler(Display *display, XErrorEvent *event)
{
    if (display == ownDisplay) {
        atomic_store(&lastOwnError, (int)event->error_code);
        return 0;
    }
    if (event->error_code == BadWindow || event->error_code == BadDrawable) {
        return 0;
    }
    return chained != NULL ? chained(display, event) : 0;
}

void MBXErrorTrapInstall(Display *own)
{
    ownDisplay = own;
    XErrorHandler previous = XSetErrorHandler(MBXErrorTrapHandler);
    if (previous != MBXErrorTrapHandler) {
        chained = previous;
    }
}

int MBXErrorTrapTake(void)
{
    return atomic_exchange(&lastOwnError, 0);
}
