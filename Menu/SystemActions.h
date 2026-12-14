/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Executes the desktop power actions (shut down, restart, log out) using a
 * single command that is chosen for the operating system that is actually
 * running, instead of trying a long list of fallback commands. */
@interface SystemActions : NSObject

+ (void)executeShutdown;
+ (void)executeRestart;
+ (void)executeLogout;

/* Whether this machine can sleep: only where powerd runs and its root
 * domain says it can suspend (arm64 machines and VMs without S3 cannot),
 * so a Sleep item is offered only where it works. */
+ (BOOL)canSleep;
/* Sleeps at once, off the main thread (sudo may ask for the password). */
+ (void)executeSleep;

@end
