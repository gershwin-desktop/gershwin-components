/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Crash reports for every failure, early ones included (Q434): installed
 * first in main.  A fatal signal (SEGV, ABRT, BUS, ILL, FPE, TRAP) writes
 * its number and a backtrace to the log with async-signal-safe calls, on
 * an alternate stack so a stack overflow is reported too, then ends the
 * process by that signal so the supervisor sees a crash and a core dump
 * can be written.  An uncaught exception is logged and aborts.  The log
 * is $MENU_CRASH_LOG, else /tmp/Menu.app.crash.log as for the old Menu;
 * a file of another user or a link there is not written (stderr
 * instead). */
void MBCrashHandlerInstall(void);

/* Writes value in decimal to buffer (at least 21 bytes), without the
   C library's formatting, which is not safe in a signal handler; returns
   the length. */
size_t MBCrashFormatNumber(char *buffer, unsigned long value);
