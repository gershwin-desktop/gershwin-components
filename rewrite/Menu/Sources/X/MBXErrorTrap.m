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
/* Only the X thread reads its own connection, so only it runs the handler
   for it and touches these. */
enum { MBXRefusalsKept = 64 };
static unsigned long refusals[MBXRefusalsKept];
static int refusalCount = 0;
static int refusalsOverflowed = 0;

static int MBXErrorTrapHandler(Display *display, XErrorEvent *event)
{
    if (display == ownDisplay) {
        atomic_store(&lastOwnError, (int)event->error_code);
        if (event->error_code == BadAccess) {
            if (refusalCount < MBXRefusalsKept) {
                refusals[refusalCount++] = event->serial;
            } else {
                refusalsOverflowed = 1;
            }
        }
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

void MBXErrorTrapBeginRefusals(void)
{
    refusalCount = 0;
    refusalsOverflowed = 0;
}

int MBXErrorTrapWasRefused(unsigned long first, unsigned long last)
{
    if (refusalsOverflowed) {
        return 1;
    }
    for (int i = 0; i < refusalCount; i++) {
        if (refusals[i] >= first && refusals[i] <= last) {
            return 1;
        }
    }
    return 0;
}
