/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* TERM and INT are held from the first line of main() until Menu's own
   handlers are in place: until then the toolkit's TERM handler would run,
   and it calls -terminate: inside the signal handler.  A signal that came
   meanwhile is delivered, to Menu's handler, on release.  Threads started
   while the signals are held keep them held, so the signals reach the
   main thread. */
void MenuHoldTerminationSignals(void);
void MenuReleaseTerminationSignals(void);
