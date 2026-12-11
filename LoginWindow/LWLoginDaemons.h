/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* The notification (gdnc) and pasteboard (gpbs) servers the login screen
 * starts as root stay for the whole session, next to the user's own: the
 * hidden LoginWindow keeps its connections to them while it waits for the
 * logout, and its AppKit posts to gdnc each time the app loses or gains the
 * focus.  Stopping them after the login made the next use fail with "port
 * was invalidated" and ended LoginWindow, which holds the X server of the
 * whole desktop; libs-base also started a new gdnc at once, so it did not
 * even save the memory.
 *
 * Defaults LoginWindow registers before AppKit starts: should the
 * notification server go away anyway, the failure is logged instead of
 * ending the process. */
NSDictionary *LWLoginWindowDefaults(void);
