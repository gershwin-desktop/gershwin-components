/*
 * Copyright (c) 2026
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

// Install crash diagnostics and fatal signal handlers early in process startup.
void MenuInstallCrashHandlers(void);

// Gives the calling thread an alternate signal stack of its own, so a stack
// overflow there is reported too (S38).  Every NSThread gets one when it
// starts; a thread started with pthread_create calls this first.  Freed
// when the thread ends; a second call does nothing.
void MenuCrashPrepareThread(void);
