/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef MB_X_ERROR_TRAP_H
#define MB_X_ERROR_TRAP_H

#include <X11/Xlib.h>

/* Xlib has one error handler for the whole process, shared with libs-back
 * (Q049).  Menu installs one, after the backend has put in its own,
 * and chains to it.  On the X thread's connection every error is expected:
 * a window it asks about can vanish between the event and the request,
 * which is normal (ARCHITECTURE.md section 2), so those errors are only
 * counted.  On any
 * other connection BadWindow and BadDrawable are dropped for the same
 * reason and the rest go to the handler that was there before. */

/* Installs the handler in front of the current one; own is the X thread's
   connection (may be NULL).  Called again, it moves back in front. */
void MBXErrorTrapInstall(Display *own);

/* The code of the last error on the own connection since the last call,
   0 for none; the X thread asks after a request whose failure matters. */
int MBXErrorTrapTake(void);

/* Key grabs go out as one batch without a round trip each; the server
   refuses a key another program holds with BadAccess, matched to its grab
   by the request's serial (Q250).  Begin forgets the serials kept so far;
   the X thread asks after its XSync whether one of [first, last] was
   refused.  More refusals than are kept count as a refusal of every
   grab. */
void MBXErrorTrapBeginRefusals(void);
int MBXErrorTrapWasRefused(unsigned long first, unsigned long last);

#endif
