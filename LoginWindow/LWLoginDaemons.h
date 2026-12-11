/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* Which of the servers the login screen started as root LoginWindow stops
 * once the session has begun.  Only the pasteboard server: LoginWindow uses
 * the pasteboard on the login screen alone, and nothing starts it again
 * meanwhile.  The notification server (gdnc) stays: LoginWindow's AppKit
 * posts to it each time the app loses or gains the focus, and libs-base
 * starts a new one at once when it is gone, so stopping it saved nothing,
 * and a post just after the stop failed with "port was invalidated" and
 * ended LoginWindow, which holds the X server of the whole desktop. */
BOOL LWReleasesLoginDaemon(const char *name);

/* Defaults LoginWindow registers before AppKit starts: a lost connection to
 * the notification server is logged instead of ending the process. */
NSDictionary *LWLoginWindowDefaults(void);
